// ============================================================================
//  Ingot — the one include for application code (and every framework file)
//
//  A build picks one OS, one architecture and a set of modules (framework.mk):
//      os.inc        the platform package's (PlatformLinux/, PlatformDarwin/
//                    include/): sections, constants
//      arch.inc      the platform package's include/arch/<arm64|x86_64>/:
//                    LA, LSTR, FN, ENTER... (the CPU macros)
//      registry.inc  the registries' entry macros (MODULES.md "Extension points")
//      core/value.inc  the value model: V_* tags, arrays, builtin object ids
//      core/thread.inc the per-thread context: the platform's thread block
//                    (platform/thread.inc), then the T_* offsets from the
//                    build's generated tvars.inc (the selected packages')
//      core/controller.inc  Core/include/arch/<arch>/: WITH_CSTR, VIEW...
//  Other packages' public headers (view.inc, session.inc, db.inc, sqlite.inc,
//  sql.inc) are included by the files that use them: a package's include/
//  is on the include path only when the package is in the build.
//
//  This file is included by architecture-specific code AND by pure-data files
//  (routes/web.s, database/tables/*.s), so it must stay instruction-free and
//  only use comments that every assembler accepts: "//" at the start of a
//  line, or C-style block comments.
// ============================================================================
.include "os.inc"
.include "arch.inc"
.include "registry.inc"
.include "core/value.inc"
.include "core/thread.inc"
.include "core/controller.inc"

// ---------------------------------------------------------------------------
//  The app contract — an application *contributes* to the framework's
//  registries (include/registry.inc); it defines no magic symbols, and
//  leaving a contribution out means "none":
//
//    routes/web.s              Route_get "/", HomeController, index, "home"
//    app/Http/Kernel.s         MIDDLEWARE _http_RedirectTrailingSlash
//    app/View/components.s     BLADE_COMPONENT "greeting", _Component_Greeting, "name"
//    app/Providers/…           SERVICE_PROVIDER _AppServiceProvider_boot
//    database/tables/users.s   USER_PROVIDER users_table, user_passwords
//
//  Every macro switches sections; the next FN (or SECTION_*) switches back.
// ---------------------------------------------------------------------------

// ---------------------------------------------------------------------------
//  Routing — routes/web.s uses these like Laravel's Route facade:
//
//      Route_get  "/posts/{slug}", PostController, show, "posts.show"
//
//  calls _PostController_show with the route parameters as (ptr, len)
//  pairs. Routes match in declaration order; `anvil route:list` lists them.
// ---------------------------------------------------------------------------
.macro Route_get uri, ctrl, meth, name=""
    ROUTE GET, "\uri", _\ctrl\()_\meth, "\ctrl@\meth", "\name"
.endm
.macro Route_post uri, ctrl, meth, name=""
    ROUTE POST, "\uri", _\ctrl\()_\meth, "\ctrl@\meth", "\name"
.endm
.macro Route_put uri, ctrl, meth, name=""
    ROUTE PUT, "\uri", _\ctrl\()_\meth, "\ctrl@\meth", "\name"
.endm
.macro Route_patch uri, ctrl, meth, name=""
    ROUTE PATCH, "\uri", _\ctrl\()_\meth, "\ctrl@\meth", "\name"
.endm
.macro Route_delete uri, ctrl, meth, name=""
    ROUTE DELETE, "\uri", _\ctrl\()_\meth, "\ctrl@\meth", "\name"
.endm

// ---------------------------------------------------------------------------
//  Class components — app/View/components.s maps <x-name> tags to asm
//  "classes" (see framework/View/ENGINE.md, components):
//
//      BLADE_COMPONENT "greeting", _Component_Greeting, "name"
//
//  The last field lists the constructor parameters (camelCase, comma
//  separated): those attributes become the handler's data, the rest go to
//  $attributes. The handler is  view_cstr handler(data_ARR)  and binds the
//  component's public properties with _view_with_*.
// ---------------------------------------------------------------------------
.macro BLADE_COMPONENT name, handler, params=""
    COMPONENT "\name", \handler, "\params"
.endm

// ---------------------------------------------------------------------------
//  Models — a static "table" is a collection:
//      .quad count, nfields, fieldnames_ptr, rows_ptr
//  rows are nfields C-string pointers each.
// ---------------------------------------------------------------------------
.equ COLL_COUNT,   0
.equ COLL_NFIELDS, 8
.equ COLL_FIELDS,  16
.equ COLL_ROWS,    24

// ---------------------------------------------------------------------------
//  The auth user provider (framework/Auth/Guard; USER_PROVIDER in
//  registry.inc): a collection whose rows are USER_FIELDS C strings — id,
//  name, email; ids are 1-based row numbers — and a list with one password
//  C-string pointer per row, in the same order, so a row handed to a view
//  carries no password. (D8 replaces this with the Eloquent User model.)
// ---------------------------------------------------------------------------
.equ USER_FIELDS, 3
.equ F_USER_EMAIL, 2

// ---------------------------------------------------------------------------
//  Removed in phase R5 (the old table-based contract): a clear error instead
//  of "unknown macro". Drop the BEGIN/END lines; see "The app contract" above.
// ---------------------------------------------------------------------------
.macro ROUTES_BEGIN
    .error "ROUTES_BEGIN/ROUTES_END are gone (Ingot R5): keep just the Route_get … lines"
.endm
.macro ROUTES_END
.endm
.macro BLADE_COMPONENTS_BEGIN
    .error "BLADE_COMPONENTS_BEGIN/_END are gone (Ingot R5): keep just the BLADE_COMPONENT lines"
.endm
.macro BLADE_COMPONENTS_END
.endm
