class_name VoiceBudget
extends RefCounted


static func remaining() -> int:
	if SettingsStore.load_current().force_exhausted:
		return 0
	return maxi(0, InworldTtsBackend.DAILY_CHARS - SpendMeter.chars_today())


static func blocked() -> bool:
	return remaining() == 0
