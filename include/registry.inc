// ============================================================================
//  registry.inc — the framework's registries (MODULES.md "Extension points").
//
//  A registry is a linker section that any object file adds fixed-size
//  records to; the program reads it at run time between REG_BOUNDS's start
//  and end (arch.inc; ELF __start_/__stop_ symbols, Mach-O section$start$ /
//  section$end$). So a module registers its own commands, hooks and drivers,
//  and the table is whatever got linked. Lookups never depend on link order:
//  every record has an order key (Support/Registry.<arch>.s).
//
//  Use the entry macros only in architecture-neutral data files (Foo.s): they
//  switch sections and leave the registry's section current.
//
//  Registries and their records (3 quads each unless noted):
//    hooks      { kind, order, fn }                 HOOK
//    commands   { name_cstr, fn, order }            COMMAND, COMMAND_SYM
//    drivers    { name_cstr, table, 0 }             DRIVER
//    helpers    { name_cstr, fn, order }            HELPER   PHP functions
//    statics    { prefix_cstr, fn, order }          STATICS  Class::* catch-all
//    methods    { class, name_cstr, fn }            METHOD   $obj->name(...)
//    props      { class, name_cstr, fn }            PROP     $obj->name
//    classes    { id, name, nameof, tostr, method, invoke }  OBJ_CLASS (6 quads)
//    arrclass   { flag, name, lcname, tostr, method, prop, new }  ARRAY_CLASS (7 quads)
//    directives { name, handler, flags, rawend }    DIRECTIVE  (4 quads)
//  and the application's contributions (R5; ingot.inc has the app-facing
//  Route_get … wrappers):
//    routes     { method, uri, handler, action, name, order }  ROUTE (6 quads)
//    middleware { fn, order, group }                MIDDLEWARE
//    components { tag_cstr, handler, params_cstr }  COMPONENT
//    users      { table, passwords, order }         USER_PROVIDER
//  An app that contributes nothing to one gets an empty registry, never a
//  link error: no routes = every request 404s, no users = nobody logs in.
//
//  Contract: framework/View/ENGINE.md, "Registries".
// ============================================================================

.equ REG_ENTRY, 24              /* bytes per record, every registry */

// --- hooks: functions other layers call without knowing who provides them.
//  Run kinds: _core_hooks_run(kind, arg) calls every fn(arg) of the kind, by
//  ascending order. Slot kinds: _core_hook_find(kind) gives the fn with the
//  highest order (an application can override the framework's), or 0.
.equ HOOK_BOOT,        1        /* run: fn(0) after .env + memory, before AppServiceProvider::boot */
.equ HOOK_REQUEST_END, 2        /* run: fn(0) at the end of a request / console command */
.equ HOOK_THREAD_EXIT, 3        /* run: fn(ctx) on a worker thread about to exit */
.equ HOOK_ERROR_PAGE,  4        /* slot: handled = fn(status, message_cstr) — abort()'s page */
.equ HOOK_VIEW_RESET,  5        /* run: fn(0) when the view layer resets for a request (_view_reset) */
.equ HOOK_REQUEST_START, 6      /* run: fn(mode) per request, after the arena + response reset: each module clears its per-request state */
.equ HOOK_REQUEST_READY, 7      /* run: fn(0) once the request is parsed, before any middleware (View::share()) */
.equ HOOK_REQUEST_HANDLED, 8    /* run: fn(0) after a request was dispatched, before its response goes out (the session's cookie) */
.equ HOOK_DISPATCH,    9        /* slot: (handled, method_mismatch) fn() — route the request (Routing) */
// HOOK_REQUEST_START's mode
.equ REQ_HTTP,         0        /* an HTTP request (and tinker) */
.equ REQ_CLI,          1        /* view:render: a request made up on the command line (the fixture session) */
.equ REQ_RECOVER,      2        /* after a fatal memory error, before the 500 page: only what rendering needs */

// --- boot: an application's service provider — fn(0) runs once at boot,
//  after every module's own boot hooks (HOOK_BOOT, order 1000 + order).
.macro SERVICE_PROVIDER fn, order=0
    HOOK HOOK_BOOT, 1000 + (\order), \fn
.endm

.macro HOOK kind, order, fn
    REGISTRY_SECTION hooks
    .quad \kind, \order, \fn
.endm

// --- commands: `ingot <name> …` → fn(argc, argv) → exit status. The highest
//  order wins when two modules register the same name.
.macro COMMAND name, fn, order=0
    SECTION_CSTRING
l_reg_cmd_\@: .asciz "\name"
    REGISTRY_SECTION commands
    .quad l_reg_cmd_\@, \fn, \order
.endm

// the name is an existing C string symbol
.macro COMMAND_SYM name_sym, fn, order=0
    REGISTRY_SECTION commands
    .quad \name_sym, \fn, \order
.endm

// --- drivers: "<kind>.<name>" → an operation table (e.g. "db.sqlite" → a
//  DRIVER, db.inc). _core_driver_find(name_cstr) → table or 0.
.macro DRIVER name, table
    SECTION_CSTRING
l_reg_drv_\@: .asciz "\name"
    REGISTRY_SECTION drivers
    .quad l_reg_drv_\@, \table, 0
.endm

// --- helpers: the PHP functions an expression may call (Support/Dispatch).
//  name → (t,a,b) fn(argv, argc). Names match case-insensitively ("Str::limit"
//  is one name); the highest order wins. The index is a hash built once by
//  a boot hook, so a lookup never walks the section.
.macro HELPER name, fn, order=0
    SECTION_CSTRING
l_reg_hlp_\@: .asciz "\name"
    REGISTRY_SECTION helpers
    .quad l_reg_hlp_\@, \fn, \order
.endm

// --- statics: "Prefix::" → (t,a,b) fn(rest_ptr, rest_len, argv, argc), for a
//  facade that resolves its static calls itself (DB::select → "select").
//  Asked only when no helper has the full name.
.macro STATICS prefix, fn, order=0
    SECTION_CSTRING
l_reg_sta_\@: .asciz "\prefix"
    REGISTRY_SECTION statics
    .quad l_reg_sta_\@, \fn, \order
.endm

// --- methods / props of builtin objects (V_OBJECT, class = OBJ_* in view.inc).
//  method: (t,a,b) fn(recv_slot, argv, argc)   prop: (t,a,b) fn(instance).
//  Names match case-insensitively; one (class, name) per record.
.macro METHOD class, name, fn
    SECTION_CSTRING
l_reg_mth_\@: .asciz "\name"
    REGISTRY_SECTION methods
    .quad \class, l_reg_mth_\@, \fn
.endm
.macro PROP class, name, fn
    SECTION_CSTRING
l_reg_prp_\@: .asciz "\name"
    REGISTRY_SECTION props
    .quad \class, l_reg_prp_\@, \fn
.endm

// --- classes: one record (CLS_SIZE bytes) per builtin object class.
//    name    a C string symbol: the class name for get_class(), or 0 —
//            get_class() then throws its TypeError
//    nameof  cstr fn(instance): the name when it depends on the instance, or 0
//    tostr   (ptr, len) fn(t,a,b): the string form, or 0 for ""
//    method  (t,a,b) fn(recv_slot, name_ptr, name_len, argv, argc): the class
//            resolves every method itself (the methods registry is not read), or 0
//    invoke  (t,a,b) fn(instance, argv, argc): the object is callable, or 0
.equ CLS_ID,     0
.equ CLS_NAME,   8
.equ CLS_NAMEOF, 16
.equ CLS_TOSTR,  24
.equ CLS_METHOD, 32
.equ CLS_INVOKE, 40
.equ CLS_SIZE,   48
.macro OBJ_CLASS id, name=0, nameof=0, tostr=0, method=0, invoke=0
    REGISTRY_SECTION classes
    .quad \id, \name, \nameof, \tostr, \method, \invoke
.endm

// --- array classes: a V_ARRAY whose ARR_FLAGS carry `flag` (core/value.inc,
//  ARRF_COLL) is an object of a class its owner implements (Collections:
//  Illuminate\Support\Collection). The core finds the record with
//  _core_arr_class (Support/Registry) and hands it the operation:
//    name    cstr: get_class()'s answer
//    lcname  cstr: the lowercased fully qualified name `new` matches
//    tostr   (ptr, len) fn(t,a,b)                 the string form
//    method  (t,a,b) fn(recv_slot, name_ptr, name_len, argv, argc)
//    prop    (t,a,b) fn(t,a,b, name_ptr, name_len)  $x->name
//    new     (t,a,b) fn(argv, argc)               new Class(...)
.equ AC_FLAG,   0
.equ AC_NAME,   8
.equ AC_LCNAME, 16
.equ AC_TOSTR,  24
.equ AC_METHOD, 32
.equ AC_PROP,   40
.equ AC_NEW,    48
.equ AC_SIZE,   56
.macro ARRAY_CLASS flag, name, lcname, tostr, method, prop, new
    REGISTRY_SECTION arrclass
    .quad \flag, \name, \lcname, \tostr, \method, \prop, \new
.endm

// --- directives: Blade's @name (View; the record is DIR_SIZE bytes, DIR_* and
//  DK_* in view.inc). A handler is  cursor fn(at_ptr, end)  with the parsed
//  directive in T_dir_tok; the directive API View offers its handlers is in
//  view.inc, "Directive API". Names match case-insensitively; one per name.
//  Write flag expressions without spaces.
.macro DIRECTIVE name, handler, flags=0, rawend
    SECTION_CSTRING
l_reg_dir_\@: .asciz "\name"
.ifnb \rawend
l_reg_dre_\@: .asciz "\rawend"
    REGISTRY_SECTION directives
    .quad l_reg_dir_\@, \handler, \flags, l_reg_dre_\@
.else
    REGISTRY_SECTION directives
    .quad l_reg_dir_\@, \handler, \flags, 0
.endif
.endm

// a DK_MID directive with its own condition (DF_ELSE_COND): in an @if-like
// block the branch runs when bool cond() holds — @elseauth, @elseguest
.macro DIRECTIVE_ELSE name, handler, cond
    SECTION_CSTRING
l_reg_dir_\@: .asciz "\name"
    REGISTRY_SECTION directives
    .quad l_reg_dir_\@, \handler, DK_MID|DF_ELSE_COND, \cond
.endm

// --- routes (Routing): one record per route, ROUTE_SIZE bytes. Routes are
//  matched and listed by ascending order, then in declaration order (the
//  router sorts the section once at boot, stably). handler is called with the
//  route parameters as (ptr, len) pairs; action and name are for route:list.
.equ RT_METHOD,  0
.equ RT_URI,     8
.equ RT_HANDLER, 16
.equ RT_ACTION,  24
.equ RT_NAME,    32
.equ RT_ORDER,   40
.equ ROUTE_SIZE, 48
.macro ROUTE method, uri, handler, action, name, order=0
    SECTION_CSTRING
l_rt_m_\@: .asciz "\method"
l_rt_u_\@: .asciz "\uri"
l_rt_a_\@: .asciz "\action"
l_rt_n_\@: .asciz "\name"
    REGISTRY_SECTION routes
    .quad l_rt_m_\@, l_rt_u_\@, \handler, l_rt_a_\@, l_rt_n_\@, \order
.endm

// --- middleware (Http): int fn() — non-zero when it answered the request
//  itself. group MW_GLOBAL runs on every request before routing (the app's
//  global stack, App\Http\Kernel); MW_WEB after a route matched, before its
//  controller (Laravel's "web" group: the session, CSRF). Within a group:
//  ascending order, then declaration order (sorted once at boot).
.equ MW_GLOBAL, 0
.equ MW_WEB,    1
.macro MIDDLEWARE fn, order=0, group=MW_GLOBAL
    REGISTRY_SECTION middleware
    .quad \fn, \order, \group
.endm

// --- components (View): <x-tag> runs a class component instead of an
//  anonymous view. params: the constructor parameters (camelCase, comma
//  separated); the handler is  view_cstr fn(data_ARR).
.macro COMPONENT tag, handler, params=""
    SECTION_CSTRING
l_reg_cmp_\@: .asciz "\tag"
l_reg_cmpp_\@: .asciz "\params"
    REGISTRY_SECTION components
    .quad l_reg_cmp_\@, \handler, l_reg_cmpp_\@
.endm

// --- users (Auth): the user provider — table is a collection (COLL_*,
//  ingot.inc) whose rows are USER_FIELDS C strings (id, name, email; ids are
//  1-based row numbers), passwords one C-string pointer per row in the same
//  order. The highest order wins.
.macro USER_PROVIDER table, passwords, order=0
    REGISTRY_SECTION users
    .quad \table, \passwords, \order
.endm
