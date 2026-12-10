// ============================================================================
//  core/controller.inc — controller helpers for application code (arm64):
//  view data and views (ingot.inc includes it after the platform's arch.inc).
// ============================================================================
// view_with "key", <reg holding cstr>
.macro WITH_CSTR key, reg
    mov x1, \reg
    LSTR x0, "\key"
    bl _view_with_cstr
.endm

.macro WITH_LIT key, text
    LSTR x1, "\text"
    LSTR x0, "\key"
    bl _view_with_cstr
.endm

.macro VIEW name
    LSTR x0, "\name"
    bl _view_make
.endm
