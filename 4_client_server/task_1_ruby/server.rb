require "socket"

HOST = "127.0.0.1"
PORT = (ARGV[0] || 4000).to_i

# Условные курсы для демонстрации: сколько RUB за 1 ед. валюты
RATES = { "RUB" => 1.0, "USD" => 90.0, "EUR" => 98.0, "GBP" => 115.0, "CNY" => 12.5 }.freeze

def handle_command(line)
  parts = line.strip.split
  return "ERROR: пустая команда" if parts.empty?

  case parts[0].upcase
  when "RATES"
    "OK: курсы к RUB -> " + RATES.map { |k, v| "#{k}=#{format('%.2f', v)}" }.join(", ")
  when "CONVERT"
    return "ERROR: формат: CONVERT <сумма> <ИЗ> <В>" unless parts.size == 4

    amount = Float(parts[1].tr(",", "."), exception: false)
    from, to = parts[2].upcase, parts[3].upcase

    return "ERROR: сумма должна быть положительным числом" unless amount && amount.finite? && amount > 0
    return "ERROR: неизвестная валюта '#{from}'" unless RATES.key?(from)
    return "ERROR: неизвестная валюта '#{to}'" unless RATES.key?(to)

    res = amount * RATES[from] / RATES[to]
    "OK: #{format('%.2f', amount)} #{from} = #{format('%.2f', res)} #{to}"
  when "EXIT", "QUIT"
    :close
  else
    "ERROR: неизвестная команда '#{parts[0]}'. Доступно: RATES, CONVERT <сумма> <ИЗ> <В>, EXIT"
  end
end

STDOUT.sync = true
server = TCPServer.new(HOST, PORT)
puts "Сервер запущен на #{HOST}:#{PORT} (Ctrl+C для остановки)"

loop do
  Thread.new(server.accept) do |client|
    label = "клиент"
    begin
      _, port, ip = client.peeraddr
      label = "#{ip}:#{port}"
      puts "[+] Подключился #{label}"
      while (line = client.gets)
        reply = handle_command(line)
        if reply == :close
          client.puts "OK: до встречи!"
          break
        end
        client.puts reply
      end
    rescue StandardError => e
      warn "[!] Ошибка (#{label}): #{e.message}"
    ensure
      client.close unless client.closed?
      puts "[-] Отключён #{label}"
    end
  end
end
