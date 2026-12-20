using Sockets

function main()
    host = length(ARGS) >= 1 ? ARGS[1] : "127.0.0.1"
    port = length(ARGS) >= 2 ? parse(Int, ARGS[2]) : 4002

    sock = try
        connect(host, port)
    catch e
        e isa Base.IOError || rethrow()
        println(stderr, "Не удалось подключиться к $host:$port - сначала запустите server.jl.")
        return
    end

    try
        println("Подключено к $host:$port")
        println("Команды: ADD <автор> | <название> | LIST | DONE <id> | DELETE <id> | RANDOM | EXIT")
        while true
            print("> "); flush(stdout)
            eof(stdin) && break
            cmd = strip(readline(stdin))
            isempty(cmd) && continue

            println(sock, cmd)
            closed = false
            while true
                if eof(sock)
                    println("Сервер закрыл соединение.")
                    closed = true; break
                end
                reply = readline(sock)
                reply == "END" && break
                println(reply)
            end
            (closed || uppercase(split(cmd; limit=2)[1]) in ("EXIT", "QUIT")) && break
        end
    catch e
        e isa Base.IOError ? println(stderr, "Соединение прервано.") : rethrow()
    finally
        isopen(sock) && close(sock)
    end
end

main()
