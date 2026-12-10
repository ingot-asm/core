// ============================================================================
//  Registries — run hooks, find commands and drivers (include/registry.inc,
//  ENGINE.md "Registries"). Stateless: every call walks the linker section,
//  so nothing is built at boot and nothing depends on link order (records
//  are ranked by their order key; equal keys fall back to the record's
//  address — give each record of a kind its own order).
//
//    void _core_hooks_run(kind, arg)            every fn(arg) of kind, ascending order
//    fn   _core_hook_find(kind)                 the fn of kind with the highest order, or 0
//    fn   _core_command_find(name_cstr)         the command's fn (highest order), or 0
//    tab  _core_driver_find(name_cstr)          the driver's table, or 0
//    rec  _core_arr_class                       an array class's record (custom convention, below)
//    void _core_reg_sort(start, end, size, keyoff)  sort records by order, stably (boot)
// ============================================================================
.include "ingot.inc"

// void _core_hooks_run(kind, arg)
//   x19 kind  x20 arg  x21 last order  x22 last record  x23 cursor  x24 end
//   x25 best record this pass
FN _core_hooks_run
    ENTER
    mov x19, x0
    mov x20, x1
    mov x21, #1
    lsl x21, x21, #63               // INT64_MIN: before every order
    mov x22, #0
1:  REG_BOUNDS x23, x24, hooks
    mov x25, #0
2:  cmp x23, x24
    b.hs 6f
    ldr x9, [x23]
    cmp x9, x19
    b.ne 5f
    ldr x10, [x23, #8]
    cmp x10, x21                    // after (last order, last record)?
    b.gt 3f
    b.lt 5f
    cmp x23, x22
    b.ls 5f
3:  cbz x25, 4f                     // before the best so far?
    ldr x11, [x25, #8]
    cmp x10, x11
    b.lt 4f
    b.gt 5f
    cmp x23, x25
    b.hs 5f
4:  mov x25, x23
5:  add x23, x23, #REG_ENTRY
    b 2b
6:  cbz x25, 9f
    ldr x21, [x25, #8]
    mov x22, x25
    ldr x9, [x25, #16]
    mov x0, x20
    blr x9
    b 1b
9:  LEAVE

// fn _core_hook_find(kind) — the highest order wins
FN _core_hook_find
    REG_BOUNDS x9, x10, hooks
    mov x11, #0                     // best record
1:  cmp x9, x10
    b.hs 4f
    ldr x12, [x9]
    cmp x12, x0
    b.ne 3f
    cbz x11, 2f
    ldr x12, [x9, #8]
    ldr x13, [x11, #8]
    cmp x12, x13
    b.lt 3f
2:  mov x11, x9
3:  add x9, x9, #REG_ENTRY
    b 1b
4:  mov x0, #0
    cbz x11, 5f
    ldr x0, [x11, #16]
5:  ret

// fn _core_command_find(name_cstr) — the highest order wins
//   x19 name  x20 cursor  x21 end  x22 best record
FN _core_command_find
    ENTER
    mov x19, x0
    REG_BOUNDS x20, x21, commands
    mov x22, #0
1:  cmp x20, x21
    b.hs 4f
    ldr x1, [x20]
    mov x0, x19
    bl _core_str_cmp_eq
    cbz x0, 3f
    cbz x22, 2f
    ldr x9, [x20, #16]
    ldr x10, [x22, #16]
    cmp x9, x10
    b.lt 3f
2:  mov x22, x20
3:  add x20, x20, #REG_ENTRY
    b 1b
4:  mov x0, #0
    cbz x22, 5f
    ldr x0, [x22, #8]
5:  LEAVE

// table _core_driver_find(name_cstr)
//   x19 name  x20 cursor  x21 end
FN _core_driver_find
    ENTER
    mov x19, x0
    REG_BOUNDS x20, x21, drivers
1:  mov x0, #0
    cmp x20, x21
    b.hs 9f
    ldr x1, [x20]
    mov x0, x19
    bl _core_str_cmp_eq
    cbnz x0, 2f
    add x20, x20, #REG_ENTRY
    b 1b
2:  ldr x0, [x20, #8]
9:  LEAVE

// void _core_reg_sort(start, end, size, keyoff) — sort a registry's records in
// place by the signed quad at keyoff, stably (equal keys keep their address
// order, i.e. declaration order within a file). Insertion sort: registries
// are short. Only at boot (HOOK_BOOT), before any thread starts.
//   x4 next record to insert  x5 its position  x6 the record before it
//   x11 quad offset in the swap
FN _core_reg_sort
    add x4, x0, x2
1:  cmp x4, x1
    b.hs 9f
    mov x5, x4
2:  cmp x5, x0
    b.ls 5f
    sub x6, x5, x2
    ldr x9, [x6, x3]
    ldr x10, [x5, x3]
    cmp x9, x10
    b.le 5f                         // in order (ties stay: stable)
    mov x11, #0
3:  ldr x9, [x6, x11]               // swap the two records
    ldr x10, [x5, x11]
    str x10, [x6, x11]
    str x9, [x5, x11]
    add x11, x11, #8
    cmp x11, x2
    b.lo 3b
    mov x5, x6
    b 2b
5:  add x4, x4, x2
    b 1b
9:  ret

// rec _core_arr_class — the ARRAY_CLASS record (registry.inc) of a flagged array
// (ARR_FLAGS & ARRF_COLL), or 0. Custom leaf convention, so a caller keeps
// its argument registers for a tail call through the record:
//   in x9 = ARR*   out x9 = record | 0   clobbers x9..x12 only (no frame)
FN _core_arr_class
    ldr x10, [x9, #ARR_FLAGS]
    REG_BOUNDS x9, x11, arrclass
1:  cmp x9, x11
    b.hs 8f
    ldr x12, [x9, #AC_FLAG]
    tst x10, x12
    b.ne 9f
    add x9, x9, #AC_SIZE
    b 1b
8:  mov x9, #0
9:  ret
