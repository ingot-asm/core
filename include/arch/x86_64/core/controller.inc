// ============================================================================
//  core/controller.inc — controller helpers for application code (x86_64):
//  view data and views (ingot.inc includes it after the platform's arch.inc).
// ============================================================================
// view_with "key", <reg holding cstr>
.macro WITH_CSTR key, reg
    mov rsi, \reg
    LSTR rdi, "\key"
    call _view_with_cstr
.endm

.macro WITH_LIT key, text
    LSTR rsi, "\text"
    LSTR rdi, "\key"
    call _view_with_cstr
.endm

.macro VIEW name
    LSTR rdi, "\name"
    call _view_make
.endm
