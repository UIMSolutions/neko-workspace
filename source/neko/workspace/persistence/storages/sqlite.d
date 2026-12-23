module neko.workspace.persistence.storages.sqlite;

import d2sqlite3;

import neko.workspace.persistence.records.schema;

@trusted:

/// Gemeinsame Verbindung für alle SQLite-Repositories.
final class SqliteDb
{
    Database db;

    /// path ":memory:" für Tests.
    this(string path)
    {
        db = Database(path);
        db.run("PRAGMA foreign_keys = ON;");
        db.run(sqliteSchema);
        // Migration bestehender Datenbanken (Layout-Spalten ab Version mit Seitenlayout)
        ensureColumn("pages", "full_width", "INTEGER NOT NULL DEFAULT 0");
        ensureColumn("pages", "hide_sidebar", "INTEGER NOT NULL DEFAULT 0");
        ensureColumn("pages", "hide_toc", "INTEGER NOT NULL DEFAULT 0");
        ensureColumn("pages", "icon", "TEXT NOT NULL DEFAULT ''");
        ensureColumn("pages", "cover_id", "TEXT NOT NULL DEFAULT ''");
        ensureColumn("pages", "view_users", "TEXT NOT NULL DEFAULT ''");
        ensureColumn("pages", "edit_users", "TEXT NOT NULL DEFAULT ''");
        // Rollen und Sperre: bestehende Benutzer behalten das Recht, Spaces anzulegen
        ensureColumn("users", "roles", "TEXT NOT NULL DEFAULT 'author'");
        ensureColumn("users", "disabled", "INTEGER NOT NULL DEFAULT 0");
    }

    private bool hasColumn(string table, string col)
    {
        auto st = db.prepare("PRAGMA table_info(" ~ table ~ ")");
        foreach (row; st.execute())
            if (row[1].as!string == col)
                return true;
        return false;
    }

    private void ensureColumn(string table, string col, string ddl)
    {
        if (!hasColumn(table, col))
            db.run("ALTER TABLE " ~ table ~ " ADD COLUMN " ~ col ~ " " ~ ddl);
    }

    void exec(Args...)(string sql, Args args)
    {
        auto st = db.prepare(sql);
        foreach (i, a; args)
        {
            // d2sqlite3 bindet einen null-String als SQL-NULL -> leere Listen verletzen NOT NULL
            static if (is(typeof(a) : const(char)[]))
                st.bind(cast(int) i + 1, a is null ? "" : a);
            else
                st.bind(cast(int) i + 1, a);
        }
        st.execute();
    }

    void tx(scope void delegate() work)
    {
        db.begin();
        try
        {
            work();
            db.commit();
        }
        catch (Exception e)
        {
            db.rollback();
            throw e;
        }
    }
}

