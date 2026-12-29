package com.centinela.centinela

import android.content.Context
import android.graphics.ImageDecoder
import android.os.Handler
import android.os.Looper
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import io.flutter.FlutterInjector
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import org.tensorflow.lite.Interpreter
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.Executors

/**
 * Lo que el móvil sabe mirar solo, sin conexión: qué planta puede ser (Iris 9,
 * con TensorFlow Lite) y qué pone en una etiqueta (ML Kit). Los dos modelos
 * van dentro de la app: no hay nada que descargar. ML Kit no manda sus
 * estadísticas: en el manifiesto se le quita la pieza que las envía.
 */
class Eyes(private val ctx: Context, messenger: BinaryMessenger) {
    private val main = Handler(Looper.getMainLooper())
    private val work = Executors.newSingleThreadExecutor()
    private var plants: Interpreter? = null
    private val recognizer by lazy { TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS) }

    init {
        MethodChannel(messenger, "centinela/ojos").setMethodCallHandler { call, result ->
            when (call.method) {
                "plant" -> background(result) { plant(call.argument<FloatArray>("input")!!) }
                "text" -> text(call.argument<String>("path") ?: "", result)
                else -> result.notImplemented()
            }
        }
    }

    private fun background(result: MethodChannel.Result, job: () -> Any?) = work.execute {
        val out = runCatching(job)
        main.post { out.fold({ result.success(it) }, { result.error("ojos", it.message, null) }) }
    }

    private fun plant(input: FloatArray): FloatArray {
        val net = plants ?: load().also { plants = it }
        val inBuf = ByteBuffer.allocateDirect(input.size * 4).order(ByteOrder.nativeOrder())
        inBuf.asFloatBuffer().put(input)
        val out = Array(1) { FloatArray(net.getOutputTensor(0).shape()[1]) }
        net.run(inBuf, out)
        return out[0]
    }

    private fun load(): Interpreter {
        val key = FlutterInjector.instance().flutterLoader().getLookupKeyForAsset("assets/saber/iris/plantas.tflite")
        val bytes = ctx.assets.open(key).use { it.readBytes() }
        val buf = ByteBuffer.allocateDirect(bytes.size).order(ByteOrder.nativeOrder()).put(bytes)
        return Interpreter(buf, Interpreter.Options().setNumThreads(4))
    }

    /** Las líneas, de arriba abajo, tal como están en la foto. */
    private fun text(path: String, result: MethodChannel.Result) {
        work.execute {
            val image = runCatching {
                // Derecha según la foto y sin pasarse: 2.000 puntos bastan para la letra pequeña.
                val bmp = ImageDecoder.decodeBitmap(ImageDecoder.createSource(File(path))) { d, info, _ ->
                    d.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
                    val big = maxOf(info.size.width, info.size.height)
                    if (big > 2400) d.setTargetSampleSize(big / 1600)
                }
                InputImage.fromBitmap(bmp, 0)
            }.getOrElse { e ->
                main.post { result.error("ojos", e.message, null) }
                return@execute
            }
            recognizer.process(image)
                .addOnSuccessListener { t ->
                    val lines = t.textBlocks.flatMap { it.lines }.sortedWith(compareBy({ it.boundingBox?.top ?: 0 }, { it.boundingBox?.left ?: 0 }))
                    result.success(lines.map { it.text })
                }
                .addOnFailureListener { e -> result.error("ojos", e.message, null) }
        }
    }
}
