import java.io.{BufferedReader, InputStreamReader, OutputStreamWriter, PrintWriter}
import java.net.{InetAddress, ServerSocket, Socket}
import java.nio.charset.StandardCharsets
import java.util.Locale
import scala.collection.mutable
import scala.util.Random

object WordServer {
  private val Host = "127.0.0.1"
  private val DefaultPort = 4000
  private val MaxAttempts = 6
  
  private val Words = Vector("инсталляция", "камера", "катапульта", "булыжник", "громоотвод", "эшелон")

  private def buildMask(secret: String, guessed: collection.Set[Char]): String =
    secret.map(ch => if (guessed.contains(ch)) ch.toString else "_").mkString(" ")

  private def handleClient(socket: Socket): Unit = {
    val label = socket.getRemoteSocketAddress.toString
    val secret = Words(Random.nextInt(Words.length))
    val guessed = mutable.Set[Char]()
    var attempts = MaxAttempts

    def status(tag: String, msg: String): String = {
      val used = if (guessed.isEmpty) "-" else guessed.toSeq.sorted.mkString(", ")
      s"$tag: $msg | Слово: ${buildMask(secret, guessed)} | Попыток: $attempts | Буквы: $used"
    }

    println(s"[+] Подключился $label (слово для проверки: $secret)")
    try {
      val in = new BufferedReader(new InputStreamReader(socket.getInputStream, StandardCharsets.UTF_8))
      val out = new PrintWriter(new OutputStreamWriter(socket.getOutputStream, StandardCharsets.UTF_8), true)
      out.println(status("START", s"Загадано букв: ${secret.length}, введите букву или exit"))

      var running = true
      while (running) {
        val raw = in.readLine()
        if (raw == null) {
          running = false
        } else {
          val text = raw.trim.toLowerCase(Locale.ROOT)
          if (text == "exit" || text == "quit") {
            out.println(s"BYE: Игра прервана. Загаданное слово: $secret")
            running = false
          } else if (text.length != 1 || !Character.isLetter(text.charAt(0))) {
            out.println("ERROR: Введите ровно одну букву (или exit).")
          } else {
            val ch = text.charAt(0)
            if (guessed.contains(ch)) {
              out.println(status("REPEAT", s"Буква '$ch' уже была"))
            } else {
              guessed.add(ch)
              if (secret.indexOf(ch.toInt) >= 0) {
                if (secret.forall(c => guessed.contains(c))) {
                  out.println(s"WIN: Победа! Слово: $secret | Осталось попыток: $attempts")
                  running = false
                } else {
                  out.println(status("OK", s"Есть буква '$ch'!"))
                }
              } else {
                attempts -= 1
                if (attempts == 0) {
                  out.println(s"LOSE: Попытки закончились. Загаданное слово: $secret")
                  running = false
                } else {
                  out.println(status("MISS", s"Буквы '$ch' нет"))
                }
              }
            }
          }
        }
      }
    } catch {
      case e: Exception => System.err.println(s"[!] Ошибка ($label): ${e.getMessage}")
    } finally {
      socket.close()
      println(s"[-] Отключён $label")
    }
  }

  def main(args: Array[String]): Unit = {
    val port = if (args.nonEmpty) args(0).toInt else DefaultPort
    val server = new ServerSocket(port, 50, InetAddress.getByName(Host))
    println(s"Сервер игры запущен на $Host:$port (Ctrl+C для остановки)")
    try {
      while (true) {
        val client = server.accept()
        new Thread(new Runnable {
          override def run(): Unit = handleClient(client)
        }).start()
      }
    } finally {
      server.close()
    }
  }
}
