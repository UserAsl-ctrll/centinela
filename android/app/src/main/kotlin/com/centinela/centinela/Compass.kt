package com.centinela.centinela

import android.content.Context
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.hardware.display.DisplayManager
import android.view.Display
import android.view.Surface
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import kotlin.math.atan2
import kotlin.math.max

/**
 * Brújula: rumbo magnético (0 = norte magnético) hacia el que apunta la parte
 * de arriba de la pantalla. Dart corrige luego al norte geográfico.
 *
 * Usa el vector de rotación del sistema, que fusiona magnetómetro,
 * acelerómetro y giroscopio y ya viene calibrado. Sin él, calcula con
 * acelerómetro + magnetómetro. Solo escucha sensores mientras Dart escucha.
 */
class Compass(private val context: Context) : EventChannel.StreamHandler, SensorEventListener {
    private val sensors = context.getSystemService(Context.SENSOR_SERVICE) as SensorManager
    private val rotation: Sensor? = sensors.getDefaultSensor(Sensor.TYPE_ROTATION_VECTOR)
    private val accel: Sensor? = sensors.getDefaultSensor(Sensor.TYPE_ACCELEROMETER)
    private val magnet: Sensor? = sensors.getDefaultSensor(Sensor.TYPE_MAGNETIC_FIELD)

    private var sink: EventChannel.EventSink? = null
    private val r = FloatArray(9)
    private val remapped = FloatArray(9)
    private val gravity = FloatArray(3)
    private var hasGravity = false
    private var magStatus = SensorManager.SENSOR_STATUS_ACCURACY_HIGH

    fun register(messenger: BinaryMessenger) {
        MethodChannel(messenger, "centinela/compass").setMethodCallHandler { call, result ->
            when (call.method) {
                "available" -> result.success(magnet != null && (rotation != null || accel != null))
                else -> result.notImplemented()
            }
        }
        EventChannel(messenger, "centinela/compass/heading").setStreamHandler(this)
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        sink = events
        hasGravity = false
        val rate = SensorManager.SENSOR_DELAY_UI
        if (rotation != null) sensors.registerListener(this, rotation, rate)
        else if (accel != null) sensors.registerListener(this, accel, rate)
        // El magnetómetro se escucha siempre: su estado dice si hay que calibrar.
        if (magnet != null) sensors.registerListener(this, magnet, rate)
    }

    override fun onCancel(arguments: Any?) {
        sensors.unregisterListener(this)
        sink = null
    }

    override fun onAccuracyChanged(sensor: Sensor, accuracy: Int) {
        if (sensor.type == Sensor.TYPE_MAGNETIC_FIELD) magStatus = accuracy
    }

    override fun onSensorChanged(e: SensorEvent) {
        when (e.sensor.type) {
            Sensor.TYPE_ROTATION_VECTOR -> {
                SensorManager.getRotationMatrixFromVector(r, e.values)
                // values[4]: error estimado del rumbo en radianes (si el móvil lo da).
                val est = if (e.values.size > 4 && e.values[4] > 0) Math.toDegrees(e.values[4].toDouble()) else -1.0
                emit(est)
            }
            Sensor.TYPE_ACCELEROMETER -> {
                // Filtro paso bajo: nos quedamos con la gravedad, no con los golpes.
                for (i in 0..2) gravity[i] = if (hasGravity) gravity[i] * 0.8f + e.values[i] * 0.2f else e.values[i]
                hasGravity = true
            }
            Sensor.TYPE_MAGNETIC_FIELD -> {
                if (rotation == null && hasGravity && SensorManager.getRotationMatrix(r, null, gravity, e.values)) emit(-1.0)
            }
        }
    }

    private fun emit(estimateDeg: Double) {
        val out = sink ?: return
        // Ejes de la pantalla según cómo esté girada.
        val (ax, ay) = when (displayRotation()) {
            Surface.ROTATION_90 -> SensorManager.AXIS_Y to SensorManager.AXIS_MINUS_X
            Surface.ROTATION_180 -> SensorManager.AXIS_MINUS_X to SensorManager.AXIS_MINUS_Y
            Surface.ROTATION_270 -> SensorManager.AXIS_MINUS_Y to SensorManager.AXIS_X
            else -> SensorManager.AXIS_X to SensorManager.AXIS_Y
        }
        SensorManager.remapCoordinateSystem(r, ax, ay, remapped)
        // Columna 1 = eje "arriba de la pantalla" en coordenadas (Este, Norte, Arriba);
        // columna 2 = eje que sale de la pantalla. Sumar la parte horizontal de
        // "arriba" y de "hacia atrás" da un rumbo estable tanto con el móvil
        // plano como de pie (cuando "arriba" apunta al cielo).
        val east = remapped[1] - remapped[2]
        val north = remapped[4] - remapped[5]
        val deg = (Math.toDegrees(atan2(east, north).toDouble()) + 360) % 360
        val statusDeg = when (magStatus) {
            SensorManager.SENSOR_STATUS_ACCURACY_HIGH -> -1.0
            SensorManager.SENSOR_STATUS_ACCURACY_MEDIUM -> 20.0
            SensorManager.SENSOR_STATUS_ACCURACY_LOW -> 40.0
            else -> 90.0 // sin fiabilidad: hay que calibrar
        }
        val acc = max(estimateDeg, statusDeg)
        out.success(mapOf("h" to deg, "a" to acc))
    }

    private fun displayRotation(): Int =
        (context.getSystemService(Context.DISPLAY_SERVICE) as DisplayManager)
            .getDisplay(Display.DEFAULT_DISPLAY)?.rotation ?: Surface.ROTATION_0
}
