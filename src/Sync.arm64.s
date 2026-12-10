// ============================================================================
//  Support\Sync — mutexes, atomics, sleeping, CPU count (phase T).
//  Contract: framework/View/ENGINE.md, "Threads"; layouts: thread.inc.
//
//    void _core_mutex_lock(m*)      m: 8 bytes, zero = unlocked. Not recursive.
//    void _core_mutex_unlock(m*)
//    void _core_sleep_us(us)
//    id   _core_thread_id()         TC_ID of the calling thread (main = 0)
//    n    _core_cpu_count()         online CPUs; 4 when the system won't say
//    new  _core_atomic_add(quad*, delta)   returns the new value (full barrier)
//    void _core_spin_pause()        give the CPU away once (sched_yield);
//                              preserves every register but x30 — for
//                              the spinlocks of Chunks/Heap
//
//  The operating-system parts (the mutex — Linux: Drepper's futex mutex;
//  Darwin: os_unfair_lock —, sleeping, yielding, the CPU count) are the
//  platform package's (_platform_mutex_lock …, P1-0e): Core makes no system
//  calls. Each entry here is a tail branch, so the registers, the flags and
//  the stack are exactly the platform function's.
// ============================================================================
.include "ingot.inc"

SECTION_DATA
.p2align 3

// ---------------------------------------------------------------------------
FN _core_mutex_lock
    b _platform_mutex_lock

FN _core_mutex_unlock
    b _platform_mutex_unlock

FN _core_spin_pause
    b _platform_spin_pause

FN _core_sleep_us
    b _platform_sleep_us

FN _core_cpu_count
    b _platform_cpu_count

// ---------------------------------------------------------------------------
// id _core_thread_id()
FN _core_thread_id
    TCTX x0
    ldr x0, [x0, #TC_ID]
    ret

// new _core_atomic_add(quad*, delta) — clobbers x9, x10
FN _core_atomic_add
1:  ldaxr x9, [x0]
    add x9, x9, x1
    stlxr w10, x9, [x0]
    cbnz w10, 1b
    mov x0, x9
    ret
