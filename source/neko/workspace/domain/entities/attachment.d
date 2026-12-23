module neko.workspace.domain.entities.attachment;

import std.datetime : SysTime;

@safe:

struct Attachment
{
    string id;
    string pageId;
    string filename;
    string mime;
    long size;
    string uploader;
    SysTime createdAt;
}
