// ============================================================================
//  Support\Sync — mutexes, atomics, sleeping, CPU count (phase T), x86-64.
//  Contract: framework/View/ENGINE.md, "Threads"; layouts: thread.inc.
//
//    void _core_mutex_lock(m*)      m: 8 bytes, zero = unlocked. Not recursive.
//    void _core_mutex_unlock(m*)
//    void _core_sleep_us(us)
//    id   _core_thread_id()         TC_ID of the calling thread (main = 0)
//    n    _core_cpu_count()         online CPUs; 4 when the system won't say
//    new  _core_atomic_add(quad*, delta)   returns the new value (lock xadd: a
//                              full barrier)
//    void _core_spin_pause()        give the CPU away once (sched_yield);
//                              preserves every register and the flags —
//                              for the spinlocks of Chunks/Heap
//
//  The operating-system parts (the futex mutex, sleeping, yielding, the CPU
//  count) are the platform package's (_platform_mutex_lock …, P1-0e): Core
//  makes no system calls. Each entry here is a tail jump, so the registers,
//  the flags and the stack are exactly the platform function's.
// ============================================================================
.include "ingot.inc"

SECTION_DATA
.p2align 3

# ---------------------------------------------------------------------------
FN _core_mutex_lock
    jmp _platform_mutex_lock

FN _core_mutex_unlock
    jmp _platform_mutex_unlock

FN _core_spin_pause
    jmp _platform_spin_pause

FN _core_sleep_us
    jmp _platform_sleep_us

FN _core_cpu_count
    jmp _platform_cpu_count

# ---------------------------------------------------------------------------
# id _core_thread_id()
FN _core_thread_id
    mov rax, qword ptr fs:[TC_ID]
    ret

# new _core_atomic_add(quad*, delta) — clobbers rax, rdx (nothing else)
FN _core_atomic_add
    mov rax, rsi
    lock xadd qword ptr [rdi], rax
    add rax, rsi
    ret
