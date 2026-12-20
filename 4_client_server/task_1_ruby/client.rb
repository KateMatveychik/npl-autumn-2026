require "socket"

HOST = ARGV[0] || "127.0.0.1"
PORT = (ARGV[1] || 4000).to_i

STDOUT.sync = true
socket = nil

begin
  socket = TCPSocket.new(HOST, PORT)
  puts "Подключено к #{HOST}:#{PORT}. Команды: RATES | CONVERT <сумма> <ИЗ> <В> | EXIT"

  loop do
    print "> "
    input = STDIN.gets
    break if input.nil?

    cmd = input.strip
    next if cmd.empty?

    socket.puts cmd
    reply = socket.gets
    if reply.nil?
      puts "Сервер закрыл соединение."
      break
    end

    puts reply
    break if %w[EXIT QUIT].include?(cmd.upcase)
  end
rescue Errno::ECONNREFUSED
  warn "Не удалось подключиться к #{HOST}:#{PORT} — сначала запустите server.rb."
ensure
  socket&.close
end
