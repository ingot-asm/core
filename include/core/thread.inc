// ============================================================================
//  thread.inc — the per-thread context (phase T). Contract: ENGINE.md,
//  "Threads". Included by ingot.inc after arch.inc. Pure data + macros:
//  no instructions outside macros, line-start // comments only.
//
//  The block's fixed header (TC_* fields, region constants) and the TCTX /
//  TLA / TLDG / TSTG macros belong to the platform interface:
//  platform/thread.inc, shipped by every platform package. Core lays the
//  per-thread engine state out after TC_V.
// ============================================================================
.include "platform/thread.inc"

// The header fields Core and the packages above it rely on (a platform
// package must not move them).
.if (TC_SELF != 0) || (TC_SQL != 8) || (TC_ID != 16) || (TC_ARENA != 128) || (TC_V != 256)
.error "core/thread.inc: the platform's thread block header does not match Core's"
.endif

// ---------------------------------------------------------------------------
//  The per-thread engine state: what were BSS / __data globals, one copy per
//  thread, at context + T_<old symbol name>. Zero at thread start. Each
//  module declares its own in include/<module>/tvars.inc; the build merges
//  the selected modules' into build/<target>/tvars.inc (tools/modules.sh,
//  framework.mk): scalars first (TLDG/TSTG reach 32 KiB), then the small
//  arrays, then the large. The owning files check the sizes against their
//  own constants.
// ---------------------------------------------------------------------------
.set TV_POS, TC_V
.macro TVAR name, size, align=8
.set TV_POS, (TV_POS + (\align) - 1) & ~((\align) - 1)
.equ T\name, TV_POS
.set TV_POS, TV_POS + (\size)
.endm
.include "tvars.inc"
.equ TC_USED, TV_POS
.if TC_USED > TC_PAGES
.error "thread.inc: the per-thread state outgrew TC_PAGES"
.endif
