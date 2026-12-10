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
REGISTRY_SECTION arrclass
REGISTRY_SECTION directives
REGISTRY_SECTION routes
REGISTRY_SECTION middleware
REGISTRY_SECTION components
REGISTRY_SECTION users

HOOK HOOK_BOOT, -100, _core_helpers_boot  /* Support/Dispatch: the helpers' hash index, before anything else boots */
