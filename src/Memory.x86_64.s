# ============================================================================
#  Illuminate\Support\Memory + Filesystem
#  The per-request arena (on the chunk pool), the fatal memory error, file
#  loading, stdout. x86-64 port of Memory.arm64.s (the design notes are there
#  and in framework/View/ENGINE.md, "Memory (phase M)").
#
#    ptr  _core_arena_alloc(size)    16-byte aligned, NOT zeroed; 0 (ARN_ERR set)
#                               or, under a _core_mem_catch, PHP's fatal error
#    void _core_arena_reset()        keeps the first block (1 MiB), frees the rest
#    (ptr, len) _core_arena_dup(ptr, len)
#    err  _core_arena_error()        MEM_E_* of the last failure
#    0/1  _core_mem_catch(buf)       setjmp-like (buf: MEMJMP_SIZE bytes; one
#                               shot). rbx, rbp, r12-r15, rsp are as they
#                               were at the call when it returns 1.
#    void _core_mem_uncatch(), _core_mem_nothrow_begin(), _core_mem_nothrow_end()
#    0    _core_mem_fail(size, reason)        (or a longjmp to the catch)
#    (ptr, len) _core_mem_fatal_message()     "Allowed memory size of ..."
#    void _core_mem_fatal_log()               "PHP Fatal error:  ..." on stderr
#    cap  _core_mem_grow(cap, need)
#    (ptr, len) _core_fd_read_heap(fd), _core_file_read_heap(path)
#
#  Register contract (callers rely on it, e.g. Database/Sqlite/Mem's
#  _sqlite_alloc): _core_arena_alloc and _core_arena_reset clobber only rax, rcx, rdx
#  (and flags) on every path — the slow paths save rdi, rsi, r8-r11 — and
#  never touch xmm registers. _core_mem_fail clobbers rax, rcx, rdx.
#
#  Threads: the arena is per thread — it lives in the thread's context at
#  TC_ARENA (thread.inc), as do the fatal message buffers; only
#  _core_chunk_alloc / _core_chunk_free are shared. ARENA_CTX is two instructions
#  (mov reg, fs:[0]; lea) and touches neither the flags nor another register.
# ============================================================================
.include "ingot.inc"
.include "core/mem.inc"

.macro ARENA_CTX reg
    TLA \reg, TC_ARENA
.endm

# _core_mem_catch buffer (MEMJMP_SIZE bytes; x86 uses the first 64)
.equ JB_RBX, 0
.equ JB_RBP, 8
.equ JB_R12, 16
.equ JB_R13, 24
.equ JB_R14, 32
.equ JB_R15, 40
.equ JB_RSP, 48
.equ JB_RIP, 56

# void _core_arena_reset() — clobbers rax, rcx, rdx
FN _core_arena_reset
    ARENA_CTX rcx
    mov rdx, qword ptr [rcx + ARN_FIRST]
    test rdx, rdx
    jz 9f
    cmp qword ptr [rdx], 0                  # more blocks than the first?
    jne ar_reset_slow
    lea rax, [rdx + ARENA_HDR]
    mov qword ptr [rcx + ARN_PTR], rax
    mov rax, qword ptr [rdx + 8]
    add rax, rdx
    mov qword ptr [rcx + ARN_END], rax
    mov qword ptr [rcx + ARN_CUR], rdx
9:  ret

# rcx = the arena, rdx = its first block (with successors)
ar_reset_slow:
    push rdi
    push rsi
    push r8
    push r9
    push r10
    push r11
    push rbx
    push r12
    sub rsp, 8                              # rsp 16-aligned
    mov rbx, rcx
    mov r12, qword ptr [rdx]                # the blocks after the first
    mov qword ptr [rdx], 0
1:  test r12, r12
    jz 2f
    mov rdi, r12
    mov rsi, qword ptr [r12 + 8]
    mov r12, qword ptr [r12]
    sub qword ptr [rbx + ARN_BYTES], rsi
    call _core_chunk_free
    jmp 1b
2:  mov qword ptr [rbx + ARN_EBYTES], 0    # the engine's blocks went too
    mov rdx, qword ptr [rbx + ARN_FIRST]
    lea rax, [rdx + ARENA_HDR]
    mov qword ptr [rbx + ARN_PTR], rax
    mov rax, qword ptr [rdx + 8]
    add rax, rdx
    mov qword ptr [rbx + ARN_END], rax
    mov qword ptr [rbx + ARN_CUR], rdx
    add rsp, 8
    pop r12
    pop rbx
    pop r11
    pop r10
    pop r9
    pop r8
    pop rsi
    pop rdi
    ret

# void _core_arena_release() — every block back to the pool, the first included
# (a worker thread that exits, phase T)
FN _core_arena_release
    ENTER
    call _core_arena_reset
    ARENA_CTX rbx
    mov rdi, qword ptr [rbx + ARN_FIRST]
    test rdi, rdi
    jz 9f
    mov rsi, qword ptr [rdi + 8]
    call _core_chunk_free
    xor eax, eax
    mov qword ptr [rbx + ARN_PTR], rax
    mov qword ptr [rbx + ARN_END], rax
    mov qword ptr [rbx + ARN_CUR], rax
    mov qword ptr [rbx + ARN_FIRST], rax
    mov qword ptr [rbx + ARN_BYTES], rax
    mov qword ptr [rbx + ARN_EBYTES], rax
9:  LEAVE

# ptr _core_arena_alloc(size) — the hottest code in the system. Fast path: one
# compare against the current block. Clobbers rax, rcx, rdx only (on every
# path). ARN_PTR is always 16-aligned, so ptr + round_up(size, 16) =
# round_down(ptr + size + 15); sizes >= 2^63 go straight to the slow path,
# so the sum cannot wrap.
FN _core_arena_alloc
    test rdi, rdi
    js ar_huge
    ARENA_CTX rcx
    mov rdx, qword ptr [rcx + ARN_PTR]
    lea rax, [rdx + rdi + 15]
    and rax, -16
    cmp rax, qword ptr [rcx + ARN_END]
    jae ar_slow                             # (also: no block yet, ptr = end = 0)
    mov qword ptr [rcx + ARN_PTR], rax
    mov rax, rdx
    ret

ar_huge:                                    # certainly too big
    mov rax, -16
    jmp 1f
ar_slow:
    sub rax, rdx                            # the aligned size
1:  push rdi
    push rsi
    push r8
    push r9
    push r10
    push r11
    sub rsp, 8                              # rsp 16-aligned
    mov rdi, rax
    call ar_grow
    add rsp, 8
    pop r11
    pop r10
    pop r9
    pop r8
    pop rsi
    pop rdi
    ret

# ptr ar_grow(aligned size) — the slow path proper (ordinary SysV call)
#   rbx size, r12 the arena, r13 new run size, r14 result
ar_grow:
    ENTER
    mov rbx, rdi
    ARENA_CTX r12
    cmp qword ptr [r12 + ARN_FIRST], 0
    jne 2f
    mov edi, ARENA_KEEP                     # the first block
    call _core_chunk_alloc
    test rax, rax
    jz 80f
    mov qword ptr [rax], 0
    mov qword ptr [rax + 8], ARENA_KEEP
    mov qword ptr [r12 + ARN_FIRST], rax
    mov qword ptr [r12 + ARN_CUR], rax
    lea rcx, [rax + ARENA_HDR]
    mov qword ptr [r12 + ARN_PTR], rcx
    lea rcx, [rax + ARENA_KEEP]
    mov qword ptr [r12 + ARN_END], rcx
    mov qword ptr [r12 + ARN_BYTES], ARENA_KEEP
2:  mov rax, qword ptr [r12 + ARN_PTR]      # fits after all (exactly at the end)?
    mov rcx, qword ptr [r12 + ARN_END]
    sub rcx, rax
    cmp rbx, rcx
    ja 3f
    lea rcx, [rax + rbx]
    mov qword ptr [r12 + ARN_PTR], rcx
    LEAVE
3:  cmp rbx, qword ptr [rip + _core_mem_item_max]
    ja 81f
    lea r13, [rbx + ARENA_HDR]              # a new block: own run or ARENA_BLOCK
    cmp rbx, ARENA_BIG
    ja 31f
    mov r13d, ARENA_BLOCK
31: add r13, MEM_CHUNK_MASK
    and r13, ~MEM_CHUNK_MASK
    cmp qword ptr [r12 + ARN_ENGINE], 0     # MEMORY_REQUEST_LIMIT: this request's
    jne 5f                                  # arena (PHP's per-request memory_limit),
    mov rax, qword ptr [r12 + ARN_BYTES]    # not counting the SQL engine's blocks
    sub rax, qword ptr [r12 + ARN_EBYTES]   # (PHP doesn't count SQLite's memory)
    add rax, r13
    jc 83f
    cmp rax, qword ptr [rip + _core_mem_req_limit]
    ja 83f
5:  mov rdi, r13
    call _core_chunk_alloc
    test rax, rax
    jz 80f
    cmp qword ptr [r12 + ARN_ENGINE], 0     # an engine block
    je 6f
    add qword ptr [r12 + ARN_EBYTES], r13
6:
    mov rcx, qword ptr [r12 + ARN_FIRST]    # chain it after the first block
    mov rdx, qword ptr [rcx]
    mov qword ptr [rax], rdx
    mov qword ptr [rax + 8], r13
    mov qword ptr [rcx], rax
    add qword ptr [r12 + ARN_BYTES], r13
    lea r14, [rax + ARENA_HDR]              # the result
    cmp rbx, ARENA_BIG
    ja 4f                                   # own run: the current block stays
    mov qword ptr [r12 + ARN_CUR], rax
    lea rcx, [r14 + rbx]
    mov qword ptr [r12 + ARN_PTR], rcx
    lea rcx, [rax + r13]
    mov qword ptr [r12 + ARN_END], rcx
4:  mov rax, r14
    LEAVE
80: mov rsi, rdx                            # the pool's reason
    jmp 82f
81: mov esi, MEM_E_ITEM
    jmp 82f
83: mov esi, MEM_E_REQ
82: mov qword ptr [r12 + ARN_ERR], rsi
    mov rdi, rbx
    call _core_mem_fail
    LEAVE

# 0 _core_mem_fail(size, reason) — a failed allocation of `size` bytes: under a
# _core_mem_catch (and outside nothrow) PHP's fatal error, else 0. Clobbers rax,
# rcx, rdx.
FN _core_mem_fail
    ARENA_CTX rcx
    mov qword ptr [rcx + ARN_ERR], rsi
    mov qword ptr [rcx + ARN_ENGINE], 0     # _sqlite_alloc's flag: it may not return
    mov rdx, qword ptr [rcx + ARN_JMP]
    test rdx, rdx
    jz 9f
    cmp qword ptr [rcx + ARN_NOTHROW], 0
    jne 9f
    mov qword ptr [rcx + ARN_JMP], 0        # one shot
    # PHP's number: a zend_string of this size is size + 24 bytes; above
    # ZEND_MM_MAX_LARGE_SIZE (2 MiB - 4 KiB) it is a huge block rounded to
    # 4 KiB, below that the failing request is a new 2 MiB chunk
    mov rax, rdi
    add rax, 24
    jc 1f
    cmp rax, 0x1ff000                       # 2093056
    jbe 1f
    add rax, 0xfff
    jc 1f
    and rax, -4096
    jmp 2f
1:  mov eax, 0x200000
2:  mov qword ptr fs:[Tl_fatal_tried], rax
    mov rdi, rdx
    jmp mem_longjmp
9:  xor eax, eax
    ret

# cap _core_mem_grow(cap, need) — leaf: max(2 cap, need), but not past
# MEMORY_ITEM_MAX - 64 while need fits under that
FN _core_mem_grow
    lea rax, [rdi + rdi]
    cmp rax, rsi
    cmovb rax, rsi
    mov rcx, qword ptr [rip + _core_mem_item_max]
    sub rcx, 64
    cmp rax, rcx
    jbe 1f
    mov rax, rcx
    cmp rsi, rcx
    cmova rax, rsi
1:  ret

# err _core_arena_error()
FN _core_arena_error
    ARENA_CTX rcx
    mov rax, qword ptr [rcx + ARN_ERR]
    ret

# 0 _core_mem_catch(buf) / 1 when a fatal error unwinds to it
FN _core_mem_catch
    mov qword ptr [rdi + JB_RBX], rbx
    mov qword ptr [rdi + JB_RBP], rbp
    mov qword ptr [rdi + JB_R12], r12
    mov qword ptr [rdi + JB_R13], r13
    mov qword ptr [rdi + JB_R14], r14
    mov qword ptr [rdi + JB_R15], r15
    lea rax, [rsp + 8]                      # the caller's rsp after the return
    mov qword ptr [rdi + JB_RSP], rax
    mov rax, qword ptr [rsp]
    mov qword ptr [rdi + JB_RIP], rax
    ARENA_CTX rcx
    mov qword ptr [rcx + ARN_JMP], rdi
    xor eax, eax
    ret

# noreturn mem_longjmp(buf) — _core_mem_catch returns 1
mem_longjmp:
    mov rbx, qword ptr [rdi + JB_RBX]
    mov rbp, qword ptr [rdi + JB_RBP]
    mov r12, qword ptr [rdi + JB_R12]
    mov r13, qword ptr [rdi + JB_R13]
    mov r14, qword ptr [rdi + JB_R14]
    mov r15, qword ptr [rdi + JB_R15]
    mov rsp, qword ptr [rdi + JB_RSP]
    mov eax, 1
    jmp qword ptr [rdi + JB_RIP]

# void _core_mem_uncatch()
FN _core_mem_uncatch
    ARENA_CTX rcx
    mov qword ptr [rcx + ARN_JMP], 0
    ret

# void _core_mem_nothrow_begin() / _core_mem_nothrow_end() — clobber rcx
FN _core_mem_nothrow_begin
    ARENA_CTX rcx
    inc qword ptr [rcx + ARN_NOTHROW]
    ret

FN _core_mem_nothrow_end
    ARENA_CTX rcx
    cmp qword ptr [rcx + ARN_NOTHROW], 0
    je 1f
    dec qword ptr [rcx + ARN_NOTHROW]
1:  ret

# (ptr, len) _core_mem_fatal_message() — PHP's text for the last fatal
#   rbx the buffer
FN _core_mem_fatal_message
    ENTER
    TLA rbx, Tl_fatal_msg
    mov rdi, rbx
    LSTR rsi, "Allowed memory size of "
    call _core_buf_cstr
    mov rdi, rax
    mov rsi, qword ptr [rip + _core_mem_limit]   # the limit that was hit: the
    ARENA_CTX rcx                           # request's (MEM_E_REQ) or the process's
    cmp qword ptr [rcx + ARN_ERR], MEM_E_REQ
    jne 1f
    mov rsi, qword ptr [rip + _core_mem_req_limit]
1:  call _core_buf_uint
    mov rdi, rax
    LSTR rsi, " bytes exhausted (tried to allocate "
    call _core_buf_cstr
    mov rdi, rax
    mov rsi, qword ptr fs:[Tl_fatal_tried]
    call _core_buf_uint
    mov rdi, rax
    LSTR rsi, " bytes)"
    call _core_buf_cstr
    mov byte ptr [rax], 0
    mov rdx, rax
    sub rdx, rbx
    mov rax, rbx
    LEAVE

# void _core_mem_fatal_log() — "PHP Fatal error:  <message>" on stderr, as PHP
# logs it
FN _core_mem_fatal_log
    sub rsp, 8
    LA rdi, _core_log_mutex                      # the three writes stay one line (threads)
    call _core_mutex_lock
    mov edi, 2
    LSTR rsi, "PHP Fatal error:  "
    mov edx, 18
    call _core_write_all
    call _core_mem_fatal_message
    mov edi, 2
    mov rsi, rax
    call _core_write_all                         # rdx = len
    mov edi, 2
    LSTR rsi, "\n"
    mov edx, 1
    call _core_write_all
    LA rdi, _core_log_mutex
    call _core_mutex_unlock
    add rsp, 8
    ret

# (ptr, len) _core_arena_dup(ptr, len) — copy a slice into the arena, NUL-terminated
FN _core_arena_dup
    push rbx
    push r12
    sub rsp, 8
    mov rbx, rdi
    mov r12, rsi
    lea rdi, [rsi + 1]
    call _core_arena_alloc
    test rax, rax
    jz 1f
    mov rdi, rax
    mov rsi, rbx
    mov rdx, r12
    mov rbx, rax
    call _core_mem_copy
    mov byte ptr [rax], 0
    mov rax, rbx
1:  mov rdx, r12
    add rsp, 8
    pop r12
    pop rbx
    ret

# (ptr, len) _core_fd_read_heap(fd) — everything up to EOF into a persistent-
# heap buffer (NUL-terminated, grown by doubling); ptr 0 on failure. Free
# it with _core_heap_free.
#   rbx fd, r12 buffer, r13 length, r14 capacity, r15 new capacity,
#   [rsp] new buffer
FN _core_fd_read_heap
    ENTER 16
    mov rbx, rdi
    mov r14d, 0x10000                       # capacity
    mov rdi, r14
    call _core_heap_alloc
    test rax, rax
    jz 9f
    mov r12, rax
    xor r13d, r13d                          # length
1:  mov rdx, r14
    sub rdx, r13
    dec rdx                                 # room (one byte for the NUL)
    jnz 2f
    lea r15, [r14 + r14]                    # full: double
    mov rdi, r15
    call _core_heap_alloc
    test rax, rax
    jz 8f
    mov qword ptr [rsp], rax
    mov rdi, rax
    mov rsi, r12
    mov rdx, r13
    call _core_mem_copy
    mov rdi, r12
    call _core_heap_free
    mov r12, qword ptr [rsp]
    mov r14, r15
    jmp 1b
2:  mov rdi, rbx
    lea rsi, [r12 + r13]
    call _read                              # rdx = room
    test rax, rax
    js 8f
    jz 3f
    add r13, rax
    jmp 1b
3:  mov byte ptr [r12 + r13], 0
    mov rax, r12
    mov rdx, r13
    LEAVE
8:  mov rdi, r12
    call _core_heap_free
9:  xor eax, eax
    xor edx, edx
    LEAVE

# (ptr, len) _core_file_read_heap(path_cstr) — a whole file into the persistent
# heap (for data that must outlive arena resets); ptr 0 on failure
FN _core_file_read_heap
    ENTER
    xor esi, esi                            # O_RDONLY
    call _open
    movsxd rbx, eax
    test rbx, rbx
    js 9f
    mov rdi, rbx
    call _core_fd_read_heap
    mov r12, rax
    mov r13, rdx
    mov rdi, rbx
    call _close
    mov rax, r12
    mov rdx, r13
    LEAVE
9:  xor eax, eax
    xor edx, edx
    LEAVE

# (ptr, len) _core_file_read(path_cstr) — whole file into the arena, ptr=0 on failure
FN _core_file_read
    ENTER
    xor esi, esi                    # O_RDONLY
    call _open
    movsxd rbx, eax                 # fd
    test rbx, rbx
    js 8f
    mov rdi, rbx
    xor esi, esi
    mov edx, 2                      # SEEK_END
    call _lseek
    mov r12, rax                    # size
    test r12, r12
    js 7f
    mov rdi, rbx
    xor esi, esi
    xor edx, edx                    # SEEK_SET
    call _lseek
    lea rdi, [r12 + 1]
    call _core_arena_alloc
    test rax, rax
    jz 7f
    mov r13, rax                    # buffer
    xor r14d, r14d                  # bytes read
1:  cmp r14, r12
    jae 2f
    mov rdi, rbx
    lea rsi, [r13 + r14]
    mov rdx, r12
    sub rdx, r14
    call _read
    test rax, rax
    js 7f
    jz 2f
    add r14, rax
    jmp 1b
2:  mov byte ptr [r13 + r14], 0
    mov rdi, rbx
    call _close
    mov rax, r13
    mov rdx, r14
    LEAVE
7:  mov rdi, rbx
    call _close
8:  xor eax, eax
    xor edx, edx
    LEAVE

# bool _core_file_exists(path_cstr)
FN _core_file_exists
    sub rsp, 8
    xor esi, esi                    # F_OK
    call _access
    add rsp, 8
    xor ecx, ecx
    test eax, eax
    sete cl
    mov eax, ecx
    ret

# void _core_write_all(fd, ptr, len)
FN _core_write_all
    ENTER
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
1:  test r13, r13
    jz 2f
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    call _write
    test rax, rax
    jle 2f
    add r12, rax
    sub r13, rax
    jmp 1b
2:  LEAVE

# void _core_print(ptr, len) / _core_print_cstr(cstr) — to stdout
FN _core_print
    mov rdx, rsi
    mov rsi, rdi
    mov edi, 1
    jmp _core_write_all

FN _core_print_cstr
    push rbx
    mov rbx, rdi
    call _core_str_len
    mov rsi, rax
    mov rdi, rbx
    call _core_print
    pop rbx
    ret

# void _core_eprint_cstr(cstr) — to stderr
FN _core_eprint_cstr
    push rbx
    mov rbx, rdi
    call _core_str_len
    mov rdx, rax
    mov rsi, rbx
    mov edi, 2
    call _core_write_all
    pop rbx
    ret

# void _core_print_uint(n)
FN _core_print_uint
    sub rsp, 40
    mov rsi, rsp
    call _core_uint_to_str
    mov rsi, rax
    mov rdi, rsp
    call _core_print
    add rsp, 40
    ret

# The request-log / stdout line lock: one log line at a time across threads
# (Foundation/Kernel's request log and _core_print's multi-part writes; moved here
# from Foundation/Threads in phase R — Support owns its own lock).
SECTION_DATA
    .p2align 3
    .globl _core_log_mutex
_core_log_mutex: .quad 0

# void _core_cm_report(msg_cstr, name_ptr, name_len) — "Blade: <msg> [name]." on stderr
# (the view layer's and the translator's diagnostics; from View/Components)
FN _core_cm_report
    ENTER
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov edi, 2
    LSTR rsi, "Blade: "
    mov edx, 7
    call _core_write_all
    mov rdi, rbx
    call _core_str_len
    mov rdx, rax
    mov rsi, rbx
    mov edi, 2
    call _core_write_all
    mov edi, 2
    LSTR rsi, " ["
    mov edx, 2
    call _core_write_all
    mov edi, 2
    mov rsi, r12
    mov rdx, r13
    call _core_write_all
    mov edi, 2
    LSTR rsi, "].\n"
    mov edx, 3
    call _core_write_all
    LEAVE
