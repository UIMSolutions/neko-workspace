module neko.workspace.ports.repositories.attachments;

import neko.workspace.domain;

@safe:

interface AttachmentRepository
{
    string nextId();
    Attachment[] byPage(string pageId);
    bool exists(string id);
    Attachment get(string id);
    const(ubyte)[] content(string id);
    void save(Attachment a, const(ubyte)[] data);
    void remove(string id);
}
