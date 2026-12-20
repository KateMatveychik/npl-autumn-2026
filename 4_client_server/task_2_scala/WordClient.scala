import java.io.{BufferedReader, InputStreamReader, OutputStreamWriter, PrintWriter}
import java.net.{ConnectException, Socket}
import java.nio.charset.StandardCharsets

object WordClient {
  def main(args: Array[String]): Unit = {
    val host = if (args.length >= 1) args(0) else "127.0.0.1"
    val port = if (args.length >= 2) args(1).toInt else 4000
    var socket: Socket = null

    try {
      socket = new Socket(host, port)
      val in = new BufferedReader(new InputStreamReader(socket.getInputStream, StandardCharsets.UTF_8))
      val out = new PrintWriter(new OutputStreamWriter(socket.getOutputStream, StandardCharsets.UTF_8), true)
      val console = new BufferedReader(new InputStreamReader(System.in, StandardCharsets.UTF_8))

      val welcome = in.readLine()
      if (welcome == null) {
        println("Сервер закрыл соединение.")
      } else {
        println(s"Подключено к $host:$port")
        println(welcome)

        var running = true
        while (running) {
          print("> ")
          Console.flush()
          val line = console.readLine()
          if (line == null) {
            running = false
          } else {
            val cmd = line.trim
            if (cmd.nonEmpty) {
              out.println(cmd)
              val reply = in.readLine()
              if (reply == null) {
                println("Сервер закрыл соединение.")
                running = false
              } else {
                println(reply)
                if (reply.startsWith("WIN:") || reply.startsWith("LOSE:") || reply.startsWith("BYE:")) {
                  running = false
                }
              }
            }
          }
        }
      }
    } catch {
      case _: ConnectException =>
        System.err.println(s"Не удалось подключиться к $host:$port — сначала запустите WordServer.")
    } finally {
      if (socket != null) socket.close()
    }
  }
}
