extends RefCounted

# CloudControl still refers to the legacy layer and its host-wide type override.
# Neither is supplied in the raster-only trial.
class GfxLayer:
	extends Control

class LegacyDefaults:
	const CloudType := -1

const GfxSingletonObject = LegacyDefaults
