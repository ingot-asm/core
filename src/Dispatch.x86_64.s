# ============================================================================
#  Dispatch — calls resolved through the registries (include/registry.inc).
#  x86-64 port of Dispatch.arm64.s (see there for the API and the index).
# ============================================================================
.include "ingot.inc"

.equ HLP_SLOTS, 512                 # a power of two

BSS d_hlp_tab, (HLP_SLOTS * 8), 3
BSS d_hlp_ready, 8, 3

SECTION_CSTRING
d_empty: .byte 0

SECTION_TEXT
# u32 d_hash(ptr, len) — leaf: FNV-1a over the ASCII-lowercased bytes
d_hash:
    mov eax, 0x811c9dc5
1:  test rsi, rsi
    jz 2f
    movzx ecx, byte ptr [rdi]
    inc rdi
    dec rsi
    lea edx, [rcx + 32]
    lea r8d, [rcx - 65]
    cmp r8d, 26
    cmovb ecx, edx
    xor eax, ecx
    imul eax, eax, 0x01000193
    jmp 1b
2:  ret

# bool d_ieq(ptr, len, cstr) — leaf: the slice equals the C string, ASCII
# case-insensitively
d_ieq:
1:  movzx ecx, byte ptr [rdx]
    inc rdx
    test rsi, rsi
    jz 3f
    test ecx, ecx
    jz 4f
    movzx eax, byte ptr [rdi]
    inc rdi
    dec rsi
    lea r8d, [rax + 32]
    lea r9d, [rax - 65]
    cmp r9d, 26
    cmovb eax, r8d
    lea r8d, [rcx + 32]
    lea r9d, [rcx - 65]
    cmp r9d, 26
    cmovb ecx, r8d
    cmp eax, ecx
    jne 4f
    jmp 1b
3:  xor eax, eax
    test ecx, ecx
    sete al
    ret
4:  xor eax, eax
    ret

# ---------------------------------------------------------------------------
#  helpers
# ---------------------------------------------------------------------------
# void _core_helpers_boot(arg) — HOOK_BOOT
#   rbx cursor  r12 end  r13 table  r14 slot index  r15 name length
#   [rsp] slot record
FN _core_helpers_boot
    ENTER 16
    REG_BOUNDS rbx, r12, helpers
    mov rax, r12
    sub rax, rbx
    xor edx, edx
    mov ecx, REG_ENTRY
    div rcx
    cmp rax, HLP_SLOTS / 2
    ja 8f                           # too many: lookups walk the section
    lea r13, [rip + d_hlp_tab]
1:  cmp rbx, r12
    jae 7f
    mov rdi, qword ptr [rbx]
    call _core_str_len
    mov r15, rax
    mov rdi, qword ptr [rbx]
    mov rsi, r15
    call d_hash
    and eax, HLP_SLOTS - 1
    mov r14, rax
2:  mov rax, qword ptr [r13 + r14 * 8]
    test rax, rax
    jz 4f
    mov qword ptr [rsp], rax
    mov rdi, qword ptr [rbx]
    mov rsi, r15
    mov rdx, qword ptr [rax]
    call d_ieq
    test rax, rax
    jnz 3f
    inc r14
    and r14, HLP_SLOTS - 1
    jmp 2b
3:  mov rax, qword ptr [rsp]
    mov rcx, qword ptr [rbx + 16]
    cmp rcx, qword ptr [rax + 16]
    jle 5f
4:  mov qword ptr [r13 + r14 * 8], rbx
5:  add rbx, REG_ENTRY
    jmp 1b
7:  mov qword ptr [rip + d_hlp_ready], 1
8:  LEAVE

# rec _core_helper_find(name_ptr, name_len) — the helpers record, or 0
FN _core_helper_find
    ENTER
    mov rbx, rdi
    mov r12, rsi
    cmp qword ptr [rip + d_hlp_ready], 0
    je 5f
    call d_hash
    and eax, HLP_SLOTS - 1
    mov r13, rax
    lea r14, [rip + d_hlp_tab]
1:  mov r15, qword ptr [r14 + r13 * 8]
    test r15, r15
    jz 8f
    mov rdi, rbx
    mov rsi, r12
    mov rdx, qword ptr [r15]
    call d_ieq
    test rax, rax
    jnz 2f
    inc r13
    and r13, HLP_SLOTS - 1
    jmp 1b
2:  mov rax, r15
    LEAVE
5:  REG_BOUNDS r13, r14, helpers    # no index: walk, the highest order wins
    xor r15d, r15d
6:  cmp r13, r14
    jae 7f
    mov rdi, rbx
    mov rsi, r12
    mov rdx, qword ptr [r13]
    call d_ieq
    test rax, rax
    jz 65f
    test r15, r15
    jz 64f
    mov rax, qword ptr [r13 + 16]
    cmp rax, qword ptr [r15 + 16]
    jle 65f
64: mov r15, r13
65: add r13, REG_ENTRY
    jmp 6b
7:  mov rax, r15
    LEAVE
8:  xor eax, eax
    LEAVE

# (t,a,b) _core_call_function(name_ptr, name_len, argv, argc)
#   rbx name  r12 len  r13 argv  r14 argc  r15 prefix length
#   [rsp] cursor  [rsp+8] end  [rsp+16] best record
FN _core_call_function
    ENTER 32
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov r14, rcx
    call _core_helper_find
    test rax, rax
    jz 1f
    mov rdi, r13
    mov rsi, r14
    call qword ptr [rax + 8]
    LEAVE
1:  xor r15d, r15d                  # the first "::" with a byte after it
2:  lea rax, [r15 + 2]
    cmp rax, r12
    jae 8f
    cmp word ptr [rbx + r15], 0x3a3a
    je 4f
    inc r15
    jmp 2b
4:  add r15, 2
    REG_BOUNDS rax, rcx, statics
    mov qword ptr [rsp], rax
    mov qword ptr [rsp + 8], rcx
    mov qword ptr [rsp + 16], 0
5:  mov rax, qword ptr [rsp]
    cmp rax, qword ptr [rsp + 8]
    jae 6f
    mov rdi, rbx
    mov rsi, r15
    mov rdx, qword ptr [rax]
    call d_ieq
    test rax, rax
    jz 55f
    mov rax, qword ptr [rsp]
    mov rcx, qword ptr [rsp + 16]
    test rcx, rcx
    jz 54f
    mov rdx, qword ptr [rax + 16]
    cmp rdx, qword ptr [rcx + 16]
    jle 55f
54: mov qword ptr [rsp + 16], rax
55: add qword ptr [rsp], REG_ENTRY
    jmp 5b
6:  mov rax, qword ptr [rsp + 16]
    test rax, rax
    jz 8f
    lea rdi, [rbx + r15]
    mov rsi, r12
    sub rsi, r15
    mov rdx, r13
    mov rcx, r14
    call qword ptr [rax + 8]
    LEAVE
8:  LSTR rdi, "Call to undefined function"
    call _core_val_set_error
    mov rax, V_NULL
    xor edx, edx
    xor ecx, ecx
    LEAVE

# rec _core_obj_class(class_id) — leaf: the classes record, or 0
FN _core_obj_class
    REG_BOUNDS rax, rcx, classes
1:  cmp rax, rcx
    jae 8f
    cmp qword ptr [rax + CLS_ID], rdi
    je 9f
    add rax, CLS_SIZE
    jmp 1b
8:  xor eax, eax
9:  ret

# (t,a,b) _core_call_method(recv_slot, name_ptr, name_len, argv, argc)
#   rbx recv  r12 name  r13 len  r14 class id  r15 cursor
#   [rsp] argv  [rsp+8] argc  [rsp+16] end
FN _core_call_method
    ENTER 32
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov qword ptr [rsp], rcx
    mov qword ptr [rsp + 8], r8
    cmp qword ptr [rbx], V_ARRAY    # an array class (ARRAY_CLASS): Collection
    jne 7f
    mov r11, qword ptr [rbx + 8]
    test byte ptr [r11 + ARR_FLAGS], ARRF_COLL
    jz 8f
    call _core_arr_class                 # keeps the argument registers
    test rax, rax
    jz 8f
    call qword ptr [rax + AC_METHOD]    # same arguments
    LEAVE
7:  cmp qword ptr [rbx], V_OBJECT
    jne 8f
    mov r14, qword ptr [rbx + 8]
    mov rdi, r14
    call _core_obj_class
    test rax, rax
    jz 0f
    mov rax, qword ptr [rax + CLS_METHOD]
    test rax, rax
    jz 0f
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    mov rcx, qword ptr [rsp]
    mov r8, qword ptr [rsp + 8]
    call rax
    LEAVE
0:  REG_BOUNDS r15, rax, methods
    mov qword ptr [rsp + 16], rax
1:  cmp r15, qword ptr [rsp + 16]
    jae 8f
    cmp qword ptr [r15], r14
    jne 3f
    mov rdi, r12
    mov rsi, r13
    mov rdx, qword ptr [r15 + 8]
    call d_ieq
    test rax, rax
    jnz 2f
3:  add r15, REG_ENTRY
    jmp 1b
2:  mov rdi, rbx
    mov rsi, qword ptr [rsp]
    mov rdx, qword ptr [rsp + 8]
    call qword ptr [r15 + 16]
    LEAVE
8:  LSTR rdi, "Call to undefined method"
    call _core_val_set_error
    mov rax, V_NULL
    xor edx, edx
    xor ecx, ecx
    LEAVE

# (t,a,b) _core_obj_prop(t,a,b, name_ptr, name_len) — V_UNDEF when unknown
#   rbx class  r12 instance  r13 name  r14 len  r15 cursor  [rsp] end
FN _core_obj_prop
    ENTER 16
    mov rbx, rsi
    mov r12, rdx
    mov r13, rcx
    mov r14, r8
    cmp rdi, V_OBJECT
    jne 8f
    REG_BOUNDS r15, rax, props
    mov qword ptr [rsp], rax
1:  cmp r15, qword ptr [rsp]
    jae 8f
    cmp qword ptr [r15], rbx
    jne 3f
    mov rdi, r13
    mov rsi, r14
    mov rdx, qword ptr [r15 + 8]
    call d_ieq
    test rax, rax
    jnz 2f
3:  add r15, REG_ENTRY
    jmp 1b
2:  mov rdi, r12
    call qword ptr [r15 + 16]
    LEAVE
8:  mov rax, V_UNDEF
    xor edx, edx
    xor ecx, ecx
    LEAVE

# (ptr, len) _core_obj_to_str(t,a,b) — the class's CLS_TOSTR, or ""
FN _core_obj_to_str
    ENTER
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov rdi, rsi
    call _core_obj_class
    test rax, rax
    jz 8f
    mov rax, qword ptr [rax + CLS_TOSTR]
    test rax, rax
    jz 8f
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    call rax
    LEAVE
8:  lea rax, [rip + d_empty]
    xor edx, edx
    LEAVE

# (t,a,b) _core_val_call(t,a,b, argv, argc) — an object whose class has
# CLS_INVOKE (a closure), or a function named by a string
FN _core_val_call
    ENTER
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov r14, rcx
    mov r15, r8
    cmp rbx, V_OBJECT
    jne 2f
    mov rdi, r12
    call _core_obj_class
    test rax, rax
    jz 8f
    mov rax, qword ptr [rax + CLS_INVOKE]
    test rax, rax
    jz 8f
    mov rdi, r13
    mov rsi, r14
    mov rdx, r15
    call rax
    LEAVE
2:  cmp rbx, V_STR
    jne 8f
    mov rdi, r12
    mov rsi, r13
    mov rdx, r14
    mov rcx, r15
    call _core_call_function
    LEAVE
8:  LSTR rdi, "Error"
    LSTR rsi, "Value not callable"
    call _core_val_throw
    mov rax, V_NULL
    xor edx, edx
    xor ecx, ecx
    LEAVE
