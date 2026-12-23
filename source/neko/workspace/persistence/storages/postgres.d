module neko.workspace.persistence.storages.postgres;

import std.conv : to;
import std.digest : LetterCase, toHexString;
import std.string : fromStringz, toStringz;

import neko.workspace.persistence.records.schema;

// ---- Minimale libpq-Bindung (stabile C-API, Text-Format) ---------------
extern (C) nothrow @nogc
{
    struct PGconn;
    struct PGresult;
    PGconn* PQconnectdb(const(char)* conninfo);
    int PQstatus(const(PGconn)* conn);
    void PQreset(PGconn* conn);
    char* PQerrorMessage(const(PGconn)* conn);
    PGresult* PQexec(PGconn* conn, const(char)* query);
    PGresult* PQexecParams(PGconn* conn, const(char)* command, int nParams, const(uint)* paramTypes,
                           const(char*)* paramValues, const(int)* paramLengths, const(int)* paramFormats,
                           int resultFormat);
    int PQresultStatus(const(PGresult)* res);
    char* PQresultErrorMessage(const(PGresult)* res);
    int PQntuples(const(PGresult)* res);
    int PQnfields(const(PGresult)* res);
    char* PQgetvalue(const(PGresult)* res, int row, int col);
    char* PQcmdTuples(PGresult* res);
    void PQclear(PGresult* res);
}

private enum CONNECTION_OK = 0;
private enum PGRES_COMMAND_OK = 1;
private enum PGRES_TUPLES_OK = 2;
private enum lockId = "7411";

@trusted:

struct PgResult
{
    string[][] rows;
    long affected;
}

/// Eine Verbindung je Prozess. libpq-Aufrufe sind synchron (kein Fiber-Wechsel),
/// daher können sich Transaktionen im vibe.d-Event-Loop nicht überlappen.
final class PgDb
{
    private PGconn* conn;
    private bool inTx;

    this(string url)
    {
        conn = PQconnectdb(url.toStringz);
        if (PQstatus(conn) != CONNECTION_OK)
            throw new Exception("PostgreSQL-Verbindung fehlgeschlagen: " ~ lastError());
        withLock({ script(postgresSchema); });
    }

    private string lastError() { return PQerrorMessage(conn).fromStringz.idup; }

    private void ensureConnected()
    {
        if (PQstatus(conn) == CONNECTION_OK)
            return;
        if (inTx)
            throw new Exception("PostgreSQL-Verbindung während einer Transaktion verloren");
        PQreset(conn);
        if (PQstatus(conn) != CONNECTION_OK)
            throw new Exception("PostgreSQL nicht erreichbar: " ~ lastError());
    }

    private PgResult consume(PGresult* res)
    {
        scope (exit) PQclear(res);
        auto status = PQresultStatus(res);
        if (status != PGRES_COMMAND_OK && status != PGRES_TUPLES_OK)
            throw new Exception("PostgreSQL: " ~ (res is null ? lastError() : PQresultErrorMessage(res).fromStringz.idup));
        PgResult r;
        foreach (i; 0 .. PQntuples(res))
        {
            string[] row;
            foreach (j; 0 .. PQnfields(res))
                row ~= PQgetvalue(res, i, j).fromStringz.idup;
            r.rows ~= row;
        }
        auto n = PQcmdTuples(res).fromStringz;
        r.affected = n.length ? n.to!long : 0;
        return r;
    }

    /// Mehrere Anweisungen ohne Parameter (Schema, BEGIN/COMMIT).
    void script(string sql) { consume(PQexec(conn, sql.toStringz)); }

    /// Parametrisierte Abfrage ($1, $2, ...) – Werte werden nie in SQL eingesetzt.
    PgResult query(string sql, string[] params...)
    {
        ensureConnected();
        const(char)*[] values;
        foreach (p; params)
            values ~= p.toStringz;
        return consume(PQexecParams(conn, sql.toStringz, cast(int) values.length, null, values.ptr, null, null, 0));
    }

    void tx(scope void delegate() work)
    {
        ensureConnected();
        script("BEGIN");
        inTx = true;
        scope (exit) inTx = false;
        try
        {
            work();
            script("COMMIT");
        }
        catch (Exception e)
        {
            script("ROLLBACK");
            throw e;
        }
    }

    /// Cluster-weite Sperre, z. B. für Schema und Beispieldaten beim Start mehrerer Replikas.
    void withLock(scope void delegate() work)
    {
        query("SELECT pg_advisory_lock(" ~ lockId ~ ")");
        scope (exit) query("SELECT pg_advisory_unlock(" ~ lockId ~ ")");
        work();
    }

    string nextVal(string sequence) { return query("SELECT nextval($1::regclass)", sequence).rows[0][0]; }
}

string toBytea(const(ubyte)[] data) { return `\x` ~ toHexString!(LetterCase.lower)(data).idup; }

ubyte[] fromBytea(string s)
{
    if (s.length < 2 || s[0 .. 2] != `\x`)
        throw new Exception("Unerwartetes bytea-Format");
    auto r = new ubyte[(s.length - 2) / 2];
    foreach (i, ref b; r)
        b = s[2 + i * 2 .. 4 + i * 2].to!ubyte(16);
    return r;
}

