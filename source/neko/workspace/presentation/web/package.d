/// Weboberfläche (tabler.io + htmx, Diet-Layout): registriert alle Controller am Router.
module neko.workspace.presentation.web;

import vibe.http.router : URLRouter;

public import neko.workspace.presentation.web.base : WebServices;
public import neko.workspace.presentation.web.i18n : Lang, parseLang;
import neko.workspace.presentation.web.account;
import neko.workspace.presentation.web.admin;
import neko.workspace.presentation.web.files;
import neko.workspace.presentation.web.help;
import neko.workspace.presentation.web.wiki;

void registerWebRoutes(URLRouter router, WebServices services) @safe
{
    new AccountController(router, services);
    new AdminController(router, services);
    new FilesController(router, services); // vor WikiController: /files/:id
    new HelpController(router, services);
    new WikiController(router, services);
}
