// ============================================================================
//  Dispatch — calls resolved through the registries (include/registry.inc):
//  PHP functions (helpers, statics), the methods and properties of builtin
//  objects (methods, props, classes), and callable values. Every module
//  registers its own; nothing here names another module's code.
//  Contract: framework/View/ENGINE.md, "Registries" and "Lang".
//
//    void  _core_helpers_boot(0)                         HOOK_BOOT: the helpers' index
//    rec   _core_helper_find(name_ptr, name_len)         helpers record, or 0
//    (t,a,b) _core_call_function(name_ptr, name_len, argv, argc)
//    (t,a,b) _core_call_method(recv_slot, name_ptr, name_len, argv, argc)
//    (t,a,b) _core_obj_prop(t,a,b, name_ptr, name_len)  V_UNDEF when unknown
//    (ptr,len) _core_obj_to_str(t,a,b)                  "" when the class has none
//    rec   _core_obj_class(class_id)                     classes record, or 0 (leaf)
//    (t,a,b) _core_val_call(t,a,b, argv, argc)          a closure, or a function
//                                                   named by a string
//
//  The helpers index: an open-addressing hash of record pointers (FNV-1a over
//  the ASCII-lowercased name), built once at boot before any thread starts
//  and read-only afterwards, so lookups need no lock. Past HLP_SLOTS / 2
//  records it is not built and lookups walk the section instead.
// ============================================================================
.include "ingot.inc"

.equ HLP_SLOTS, 512                 // a power of two

BSS d_hlp_tab, (HLP_SLOTS * 8), 3
BSS d_hlp_ready, 8, 3

SECTION_CSTRING
d_empty: .byte 0

SECTION_TEXT
.p2align 2
// u32 d_hash(ptr, len) — leaf: FNV-1a over the ASCII-lowercased bytes
d_hash:
    mov w9, #0x9dc5
    movk w9, #0x811c, lsl #16
    mov w10, #0x0193
    movk w10, #0x0100, lsl #16
1:  cbz x1, 2f
    ldrb w11, [x0], #1
    sub x1, x1, #1
    sub w12, w11, #65
    cmp w12, #26
    add w12, w11, #32
    csel w11, w12, w11, lo
    eor w9, w9, w11
    mul w9, w9, w10
    b 1b
2:  mov w0, w9
    ret

// bool d_ieq(ptr, len, cstr) — leaf: the slice equals the C string, ASCII
// case-insensitively
d_ieq:
1:  ldrb w4, [x2], #1
    cbz x1, 3f
    cbz w4, 4f
    ldrb w3, [x0], #1
    sub x1, x1, #1
    sub w5, w3, #65
    cmp w5, #26
    add w5, w3, #32
    csel w3, w5, w3, lo
    sub w5, w4, #65
    cmp w5, #26
    add w5, w4, #32
    csel w4, w5, w4, lo
    cmp w3, w4
    b.ne 4f
    b 1b
3:  cmp w4, #0
    cset x0, eq
    ret
4:  mov x0, #0
    ret

// ---------------------------------------------------------------------------
//  helpers
// ---------------------------------------------------------------------------
// void _core_helpers_boot(arg) — HOOK_BOOT. Equal names: the higher order keeps
// the slot (equal orders: the first record).
//   x19 cursor  x20 end  x21 table  x22 slot index  x23 slot record  x24 name length
FN _core_helpers_boot
    ENTER
    REG_BOUNDS x19, x20, helpers
    sub x9, x20, x19
    mov x10, #REG_ENTRY
    udiv x9, x9, x10
    cmp x9, #(HLP_SLOTS / 2)
    b.hi 8f                         // too many: lookups walk the section
    LA x21, d_hlp_tab
1:  cmp x19, x20
    b.hs 7f
    ldr x0, [x19]
    bl _core_str_len
    mov x24, x0
    ldr x0, [x19]
    mov x1, x24
    bl d_hash
    and x22, x0, #(HLP_SLOTS - 1)
2:  ldr x23, [x21, x22, lsl #3]
    cbz x23, 4f
    ldr x0, [x19]
    mov x1, x24
    ldr x2, [x23]
    bl d_ieq
    cbnz x0, 3f
    add x22, x22, #1
    and x22, x22, #(HLP_SLOTS - 1)
    b 2b
3:  ldr x9, [x19, #16]
    ldr x10, [x23, #16]
    cmp x9, x10
    b.le 5f
4:  str x19, [x21, x22, lsl #3]
5:  add x19, x19, #REG_ENTRY
    b 1b
7:  mov x9, #1
    STG x9, d_hlp_ready, x10
8:  LEAVE

// rec _core_helper_find(name_ptr, name_len) — the helpers record, or 0
FN _core_helper_find
    ENTER
    mov x19, x0
    mov x20, x1
    LDG x9, d_hlp_ready
    cbz x9, 5f
    bl d_hash
    and x21, x0, #(HLP_SLOTS - 1)
    LA x22, d_hlp_tab
1:  ldr x23, [x22, x21, lsl #3]
    cbz x23, 8f
    mov x0, x19
    mov x1, x20
    ldr x2, [x23]
    bl d_ieq
    cbnz x0, 2f
    add x21, x21, #1
    and x21, x21, #(HLP_SLOTS - 1)
    b 1b
2:  mov x0, x23
    LEAVE
5:  REG_BOUNDS x21, x22, helpers    // no index: walk, the highest order wins
    mov x23, #0
6:  cmp x21, x22
    b.hs 7f
    mov x0, x19
    mov x1, x20
    ldr x2, [x21]
    bl d_ieq
    cbz x0, 65f
    cbz x23, 64f
    ldr x9, [x21, #16]
    ldr x10, [x23, #16]
    cmp x9, x10
    b.le 65f
64: mov x23, x21
65: add x21, x21, #REG_ENTRY
    b 6b
7:  mov x0, x23
    LEAVE
8:  mov x0, #0
    LEAVE

// (t,a,b) _core_call_function(name_ptr, name_len, argv, argc) — a helper by its
// full name, else "Prefix::rest" through the statics registry (the DB
// facade), else the "Call to undefined function" error and null
//   x19 name  x20 len  x21 argv  x22 argc  x23 prefix length
//   x24 cursor  x25 end  x26 best record
FN _core_call_function
    ENTER
    mov x19, x0
    mov x20, x1
    mov x21, x2
    mov x22, x3
    bl _core_helper_find
    cbz x0, 1f
    ldr x9, [x0, #8]
    mov x0, x21
    mov x1, x22
    blr x9
    LEAVE
1:  mov x23, #0                     // the first "::" with a byte after it
2:  add x9, x23, #2
    cmp x9, x20
    b.hs 8f
    add x10, x19, x23
    ldrb w11, [x10]
    cmp w11, #':'
    b.ne 3f
    ldrb w11, [x10, #1]
    cmp w11, #':'
    b.eq 4f
3:  add x23, x23, #1
    b 2b
4:  add x23, x23, #2
    REG_BOUNDS x24, x25, statics
    mov x26, #0
5:  cmp x24, x25
    b.hs 6f
    mov x0, x19
    mov x1, x23
    ldr x2, [x24]
    bl d_ieq
    cbz x0, 55f
    cbz x26, 54f
    ldr x9, [x24, #16]
    ldr x10, [x26, #16]
    cmp x9, x10
    b.le 55f
54: mov x26, x24
55: add x24, x24, #REG_ENTRY
    b 5b
6:  cbz x26, 8f
    ldr x9, [x26, #8]
    add x0, x19, x23
    sub x1, x20, x23
    mov x2, x21
    mov x3, x22
    blr x9
    LEAVE
8:  LSTR x0, "Call to undefined function"
    bl _core_val_set_error
    mov x0, #V_NULL
    mov x1, #0
    mov x2, #0
    LEAVE

// rec _core_obj_class(class_id) — leaf: the classes record, or 0
FN _core_obj_class
    REG_BOUNDS x9, x10, classes
1:  cmp x9, x10
    b.hs 8f
    ldr x11, [x9, #CLS_ID]
    cmp x11, x0
    b.eq 9f
    add x9, x9, #CLS_SIZE
    b 1b
8:  mov x0, #0
    ret
9:  mov x0, x9
    ret

// (t,a,b) _core_call_method(recv_slot, name_ptr, name_len, argv, argc) — a
// Collection (Support/Collection), a class that resolves its own methods
// (CLS_METHOD), else the methods registry: handler(recv_slot, argv, argc)
//   x19 recv  x20 name  x21 len  x22 argv  x23 argc  x24 class id
//   x25 cursor  x26 end
FN _core_call_method
    ENTER
    mov x19, x0
    mov x20, x1
    mov x21, x2
    mov x22, x3
    mov x23, x4
    ldr x9, [x19]
    cmp x9, #V_ARRAY                // an array class (ARRAY_CLASS): Collection
    b.ne 7f
    ldr x10, [x19, #8]
    ldr x11, [x10, #ARR_FLAGS]
    tbz x11, #1, 8f
    mov x9, x10
    bl _core_arr_class                   // keeps the argument registers
    cbz x9, 8f
    ldr x9, [x9, #AC_METHOD]
    blr x9                          // same arguments
    LEAVE
7:  cmp x9, #V_OBJECT
    b.ne 8f
    ldr x24, [x19, #8]
    mov x0, x24
    bl _core_obj_class
    cbz x0, 0f
    ldr x9, [x0, #CLS_METHOD]
    cbz x9, 0f
    mov x0, x19
    mov x1, x20
    mov x2, x21
    mov x3, x22
    mov x4, x23
    blr x9
    LEAVE
0:  REG_BOUNDS x25, x26, methods
1:  cmp x25, x26
    b.hs 8f
    ldr x9, [x25]
    cmp x9, x24
    b.ne 3f
    mov x0, x20
    mov x1, x21
    ldr x2, [x25, #8]
    bl d_ieq
    cbnz x0, 2f
3:  add x25, x25, #REG_ENTRY
    b 1b
2:  ldr x9, [x25, #16]
    mov x0, x19
    mov x1, x22
    mov x2, x23
    blr x9
    LEAVE
8:  LSTR x0, "Call to undefined method"
    bl _core_val_set_error
    mov x0, #V_NULL
    mov x1, #0
    mov x2, #0
    LEAVE

// (t,a,b) _core_obj_prop(t,a,b, name_ptr, name_len) — the props registry:
// getter(instance); V_UNDEF when unknown
//   x19 class  x20 instance  x21 name  x22 len  x23 cursor  x24 end
FN _core_obj_prop
    ENTER
    mov x19, x1
    mov x20, x2
    mov x21, x3
    mov x22, x4
    cmp x0, #V_OBJECT
    b.ne 8f
    REG_BOUNDS x23, x24, props
1:  cmp x23, x24
    b.hs 8f
    ldr x9, [x23]
    cmp x9, x19
    b.ne 3f
    mov x0, x21
    mov x1, x22
    ldr x2, [x23, #8]
    bl d_ieq
    cbnz x0, 2f
3:  add x23, x23, #REG_ENTRY
    b 1b
2:  ldr x9, [x23, #16]
    mov x0, x20
    blr x9
    LEAVE
8:  mov x0, #V_UNDEF
    mov x1, #0
    mov x2, #0
    LEAVE

// (ptr, len) _core_obj_to_str(t,a,b) — the class's CLS_TOSTR, or ""
FN _core_obj_to_str
    ENTER
    mov x19, x0
    mov x20, x1
    mov x21, x2
    mov x0, x1
    bl _core_obj_class
    cbz x0, 8f
    ldr x9, [x0, #CLS_TOSTR]
    cbz x9, 8f
    mov x0, x19
    mov x1, x20
    mov x2, x21
    blr x9
    LEAVE
8:  LA x0, d_empty
    mov x1, #0
    LEAVE

// (t,a,b) _core_val_call(t,a,b, argv, argc) — call a callable value: an object
// whose class has CLS_INVOKE (a closure), or a function named by a string
// ('strtoupper')
FN _core_val_call
    ENTER
    mov x19, x0
    mov x20, x1
    mov x21, x2
    mov x22, x3
    mov x23, x4
    cmp x19, #V_OBJECT
    b.ne 2f
    mov x0, x20
    bl _core_obj_class
    cbz x0, 8f
    ldr x9, [x0, #CLS_INVOKE]
    cbz x9, 8f
    mov x0, x21
    mov x1, x22
    mov x2, x23
    blr x9
    LEAVE
2:  cmp x19, #V_STR
    b.ne 8f
    mov x0, x20
    mov x1, x21
    mov x2, x22
    mov x3, x23
    bl _core_call_function
    LEAVE
8:  LSTR x0, "Error"
    LSTR x1, "Value not callable"
    bl _core_val_throw
    mov x0, #V_NULL
    mov x1, #0
    mov x2, #0
    LEAVE
