// ============================================================================
//  support/tvars.inc — per-thread state of Support (Core): values, json, floats, the memory manager.
//  TVAR name, size[, align]: one copy per thread at context + T<name> (zero at
//  thread start). The build merges the selected modules' files, in layer
//  order, into build/<target>/tvars.inc (tools/modules.sh): scalars (no
//  align argument) first, so TLDG/TSTG reach them, then the arrays.
//  Line-start // comments and trailing /* */ comments only.
// ============================================================================
TVAR _val_error, 8
TVAR _val_exc, 8                 /* D5: PHP class (cstr) of the error, 0 = an engine error */
TVAR l_fatal_tried, 8
TVAR _jd_st, 32, 16
TVAR _val_jstate, 32, 16
TVAR l_fatal_msg, 128, 16
TVAR _fl_out, 64, 16
TVAR _fl_b0, 1608, 16
TVAR _fl_b1, 1608, 16
TVAR _fl_b2, 1608, 16
TVAR _fl_b3, 1608, 16
TVAR _fl_b4, 1608, 16
TVAR _fl_dH, 880, 16
TVAR _fl_dV, 880, 16
TVAR _fl_dL, 880, 16
TVAR _fl_dT, 880, 16
TVAR _fl_dig, 880, 16
TVAR _fl_sdig, 816, 16
TVAR _fl_pad, 720, 16
TVAR _val_trash, 0x10000, 16
