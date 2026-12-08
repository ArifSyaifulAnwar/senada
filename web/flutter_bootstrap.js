{{flutter_js}}
{{flutter_build_config}}

// CanvasKit's WebGL shaders fail on some browsers when opening Attendance.
// The renderer is chosen once at startup, so a route-specific setting cannot
// protect screens opened later through in-app navigation.
_flutter.loader.load({
  config: { renderer: 'canvaskit', canvasKitForceCpuOnly: true },
});
