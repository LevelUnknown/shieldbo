@tool
extends EditorPlugin
## (1.0.47) Adds Google's Play In-App Review library to the Android app when it's exported (Gradle build).
## Nothing else: the game calls the library itself through JavaClassWrapper (res://review.gd).

const ANDROID_DEPENDENCIES: Array = [
	"com.google.android.play:review:2.0.2",  # latest In-App Reviews release (Oct 2024)
]

var _export_plugin: AndroidExportPlugin


func _enter_tree() -> void:
	_export_plugin = AndroidExportPlugin.new()
	add_export_plugin(_export_plugin)


func _exit_tree() -> void:
	remove_export_plugin(_export_plugin)
	_export_plugin = null


class AndroidExportPlugin extends EditorExportPlugin:
	func _supports_platform(platform: EditorExportPlatform) -> bool:
		return platform is EditorExportPlatformAndroid

	func _get_android_dependencies(platform: EditorExportPlatform, debug: bool) -> PackedStringArray:
		return PackedStringArray(ANDROID_DEPENDENCIES)

	func _get_name() -> String:
		return "InappReview"
