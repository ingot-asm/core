# ============================================================================
#  Registries — run hooks, find commands and drivers (x86-64 port of
#  Registry.arm64.s; include/registry.inc, ENGINE.md "Registries").
#  Stateless: every call walks the linker section, so nothing is built at boot
#  and nothing depends on link order (records are ranked by their order key;
#  equal keys fall back to the record's address).
#
#    void _core_hooks_run(kind, arg)            every fn(arg) of kind, ascending order
#    fn   _core_hook_find(kind)                 the fn of kind with the highest order, or 0
#    fn   _core_command_find(name_cstr)         the command's fn (highest order), or 0
#    tab  _core_driver_find(name_cstr)          the driver's table, or 0
#    rec  _core_arr_class                       an array class's record (custom convention, below)
#    void _core_reg_sort(start, end, size, keyoff)  sort records by order, stably (boot)
# ============================================================================
.include "ingot.inc"

# void _core_hooks_run(kind, arg)
#   rbx kind  r12 arg  r13 last order  r14 last record  r15 best record
#   scan: rsi cursor, rdi end, r8/r9 (each pass rescans from the start, so
#   nothing caller-saved lives across the hook's call)
FN _core_hooks_run
    ENTER
    mov rbx, rdi
    mov r12, rsi
    mov r13, 1
    shl r13, 63                             # INT64_MIN: before every order
    xor r14d, r14d
1:  REG_BOUNDS rsi, rdi, hooks
    xor r15d, r15d
2:  cmp rsi, rdi
    jae 6f
    cmp qword ptr [rsi], rbx
    jne 5f
    mov r8, qword ptr [rsi + 8]
    cmp r8, r13                             # after (last order, last record)?
    jg 3f
    jl 5f
    cmp rsi, r14
    jbe 5f
3:  test r15, r15                           # before the best so far?
    jz 4f
    mov r9, qword ptr [r15 + 8]
    cmp r8, r9
    jl 4f
    jg 5f
    cmp rsi, r15
    jae 5f
4:  mov r15, rsi
5:  add rsi, REG_ENTRY
    jmp 2b
6:  test r15, r15
    jz 9f
    mov r13, qword ptr [r15 + 8]
    mov r14, r15
    mov rdi, r12
    call qword ptr [r15 + 16]
    jmp 1b
9:  LEAVE

# fn _core_hook_find(kind) — the highest order wins
FN _core_hook_find
    REG_BOUNDS rsi, rdx, hooks
    xor ecx, ecx                            # best record
1:  cmp rsi, rdx
    jae 4f
    cmp qword ptr [rsi], rdi
    jne 3f
    test rcx, rcx
    jz 2f
    mov r8, qword ptr [rsi + 8]
    cmp r8, qword ptr [rcx + 8]
    jl 3f
2:  mov rcx, rsi
3:  add rsi, REG_ENTRY
    jmp 1b
4:  xor eax, eax
    test rcx, rcx
    jz 5f
    mov rax, qword ptr [rcx + 16]
5:  ret

# fn _core_command_find(name_cstr) — the highest order wins
#   rbx name  r12 cursor  r13 end  r14 best record
FN _core_command_find
    ENTER
    mov rbx, rdi
    REG_BOUNDS r12, r13, commands
    xor r14d, r14d
1:  cmp r12, r13
    jae 4f
    mov rdi, rbx
    mov rsi, qword ptr [r12]
    call _core_str_cmp_eq
    test rax, rax
    jz 3f
    test r14, r14
    jz 2f
    mov rax, qword ptr [r12 + 16]
    cmp rax, qword ptr [r14 + 16]
    jl 3f
2:  mov r14, r12
3:  add r12, REG_ENTRY
    jmp 1b
4:  xor eax, eax
    test r14, r14
    jz 5f
    mov rax, qword ptr [r14 + 8]
5:  LEAVE

# table _core_driver_find(name_cstr)
#   rbx name  r12 cursor  r13 end
FN _core_driver_find
    ENTER
    mov rbx, rdi
    REG_BOUNDS r12, r13, drivers
1:  xor eax, eax
    cmp r12, r13
    jae 9f
    mov rdi, rbx
    mov rsi, qword ptr [r12]
    call _core_str_cmp_eq
    test rax, rax
    jnz 2f
    add r12, REG_ENTRY
    jmp 1b
2:  mov rax, qword ptr [r12 + 8]
9:  LEAVE

# void _core_reg_sort(start, end, size, keyoff) — sort a registry's records in
# place by the signed quad at keyoff, stably (equal keys keep their address
# order, i.e. declaration order within a file). Insertion sort: registries
# are short. Only at boot (HOOK_BOOT), before any thread starts.
#   r8 next record to insert  r9 its position  r10 the record before it
#   r11 quad offset in the swap
FN _core_reg_sort
    ENTER
    lea r8, [rdi + rdx]
1:  cmp r8, rsi
    jae 9f
    mov r9, r8
2:  cmp r9, rdi
    jbe 5f
    mov r10, r9
    sub r10, rdx
    mov rax, qword ptr [r10 + rcx]
    cmp rax, qword ptr [r9 + rcx]
    jle 5f                                  # in order (ties stay: stable)
    xor r11d, r11d
3:  mov rax, qword ptr [r10 + r11]          # swap the two records
    mov rbx, qword ptr [r9 + r11]
    mov qword ptr [r10 + r11], rbx
    mov qword ptr [r9 + r11], rax
    add r11, 8
    cmp r11, rdx
    jb 3b
    mov r9, r10
    jmp 2b
5:  add r8, rdx
    jmp 1b
9:  LEAVE

# rec _core_arr_class — the ARRAY_CLASS record (registry.inc) of a flagged array
# (ARR_FLAGS & ARRF_COLL), or 0. Custom leaf convention, so a caller keeps
# its argument registers for a tail call through the record:
#   in r11 = ARR*   out rax = record | 0   clobbers rax, r10, r11 only
FN _core_arr_class
    mov r11, qword ptr [r11 + ARR_FLAGS]
    REG_BOUNDS rax, r10, arrclass
1:  cmp rax, r10
    jae 8f
    test r11, qword ptr [rax + AC_FLAG]
    jnz 9f
    add rax, AC_SIZE
    jmp 1b
8:  xor eax, eax
9:  ret
