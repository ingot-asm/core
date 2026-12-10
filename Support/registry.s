// ============================================================================
//  The registries' owner: declares each registry's section (empty here), so
//  its start/end symbols exist even when nothing registers into it
//  (include/registry.inc, ENGINE.md "Registries").
// ============================================================================
.include "ingot.inc"

REGISTRY_SECTION hooks
REGISTRY_SECTION commands
REGISTRY_SECTION drivers
REGISTRY_SECTION helpers
REGISTRY_SECTION statics
REGISTRY_SECTION methods
REGISTRY_SECTION props
REGISTRY_SECTION classes
REGISTRY_SECTION directives
REGISTRY_SECTION routes
REGISTRY_SECTION middleware
REGISTRY_SECTION components
REGISTRY_SECTION users

HOOK HOOK_BOOT, -100, _helpers_boot  /* Support/Dispatch: the helpers' hash index, before anything else boots */

// --- Support/Collection.<arch>.s (D6): collect(), Collection::…
//  (\Illuminate\Support\Collection::make: the namespace is dropped). A
//  Collection is a flagged array (ARRF_COLL), not a builtin object class:
//  Dispatch hands its methods and properties to _coll_method / _coll_prop.
HELPER "collect", _coll_fn_collect
HELPER "Collection::make", _coll_fn_make
HELPER "Collection::wrap", _coll_fn_wrap
HELPER "Collection::empty", _coll_fn_empty
HELPER "Collection::times", _coll_fn_times
HELPER "Collection::range", _coll_fn_range
