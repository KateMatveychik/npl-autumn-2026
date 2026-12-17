import java.util.concurrent.Executors
import java.util.concurrent.Future
import kotlin.math.abs
import kotlin.random.Random

// Генерация случайной квадратной матрицы размером n x n
fun generateMatrix(n: Int, random: Random): Array<DoubleArray> {
    return Array(n) {
        DoubleArray(n) { random.nextDouble(-10.0, 10.0) }
    }
}

// Умножение диапазона строк [startRow; endRow) матрицы A на матрицу B с записью в C
fun multiplyRows(
    a: Array<DoubleArray>,
    b: Array<DoubleArray>,
    c: Array<DoubleArray>,
    startRow: Int,
    endRow: Int
) {
    val n = b.size
    for (i in startRow until endRow) {
        val rowA = a[i]
        val rowC = c[i]
        for (k in 0 until n) {
            val aik = rowA[k]
            val rowB = b[k]
            for (j in 0 until n) {
                rowC[j] += aik * rowB[j]
            }
        }
    }
}

// Однопоточное умножение матриц
fun multiplySingleThread(a: Array<DoubleArray>, b: Array<DoubleArray>): Array<DoubleArray> {
    val n = a.size
    val c = Array(n) { DoubleArray(n) }
    multiplyRows(a, b, c, 0, n)
    return c
}

// Многопоточное умножение матриц по горизонтальным полосам через ExecutorService
fun multiplyParallel(
    a: Array<DoubleArray>,
    b: Array<DoubleArray>,
    numThreads: Int
): Array<DoubleArray> {
    val n = a.size
    val c = Array(n) { DoubleArray(n) }
    val executor = Executors.newFixedThreadPool(numThreads)

    try {
        val baseRows = n / numThreads
        val extraRows = n % numThreads
        val futures = ArrayList<Future<*>>(numThreads)

        var currentRow = 0
        for (t in 0 until numThreads) {
            val rowsCount = baseRows + if (t < extraRows) 1 else 0
            val startRow = currentRow
            val endRow = startRow + rowsCount
            currentRow = endRow

            if (startRow < endRow) {
                futures.add(
                    executor.submit {
                        multiplyRows(a, b, c, startRow, endRow)
                    }
                )
            }
        }

        // Ожидаем завершения всех рабочих потоков
        for (future in futures) {
            future.get()
        }
    } finally {
        executor.shutdown()
    }

    return c
}

// Проверка совпадения матриц с учётом погрешности чисел с плавающей точкой
fun matricesEqual(
    m1: Array<DoubleArray>,
    m2: Array<DoubleArray>,
    eps: Double = 1e-9
): Boolean {
    for (i in m1.indices) {
        for (j in m1[i].indices) {
            if (abs(m1[i][j] - m2[i][j]) > eps) {
                return false
            }
        }
    }
    return true
}

fun main() {
    val n = 800
    val numThreads = Runtime.getRuntime().availableProcessors()
    val random = Random(42)

    val a = generateMatrix(n, random)
    val b = generateMatrix(n, random)

    // Прогрев JIT-компилятора JVM
    multiplySingleThread(generateMatrix(100, random), generateMatrix(100, random))

    val startSingle = System.nanoTime()
    val singleResult = multiplySingleThread(a, b)
    val timeSingleMs = (System.nanoTime() - startSingle) / 1_000_000.0

    val startParallel = System.nanoTime()
    val parallelResult = multiplyParallel(a, b, numThreads)
    val timeParallelMs = (System.nanoTime() - startParallel) / 1_000_000.0

    val isCorrect = matricesEqual(singleResult, parallelResult)
    val speedup = timeSingleMs / timeParallelMs

    println("Размер матриц: ${n}x${n}")
    println("Количество потоков: $numThreads")
    println("Результаты совпадают: $isCorrect")
    println(String.format("Время (1 поток): %.2f мс", timeSingleMs))
    println(String.format("Время (%d потоков): %.2f мс", numThreads, timeParallelMs))
    println(String.format("Ускорение: %.2fx", speedup))
}
