# The ML Kit bridge references optional scripts, but the app uses only Latin OCR.
-dontwarn com.google.mlkit.vision.text.chinese.**
-dontwarn com.google.mlkit.vision.text.devanagari.**
-dontwarn com.google.mlkit.vision.text.japanese.**
-dontwarn com.google.mlkit.vision.text.korean.**
-keep class * implements com.google.firebase.components.ComponentRegistrar { <init>(); }

# ONNX Runtime JNI looks up Java classes by name (e.g. TensorInfo) via FindClass.
-keep class ai.onnxruntime.** { *; }
