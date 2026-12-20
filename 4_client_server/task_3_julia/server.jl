using Sockets, Random

mutable struct Book
    id::Int
    author::String
    title::String
    done::Bool
end

mutable struct Library
    books::Vector{Book}
    next_id::Int
    lock::ReentrantLock
end

function make_library()
    books = [
        Book(1, "Сьюзен Коллинз", "Голодные игры", true),
        Book(2, "Маргарет Митчелл", "Унесённые ветром", true),
        Book(3, "Сьюзен Коллинз", "Сойка-пересмешница", false),
        Book(4, "Герман Гессе", "Игра в бисер", false),
        Book(5, "Лю Цысинь", "Задача трёх тел", false),
    ]
    Library(books, length(books) + 1, ReentrantLock())
end

function handle_command(raw::AbstractString, lib::Library)
    line = strip(raw)
    isempty(line) && return (["ERROR: пустая команда."], false)

    parts = split(line; limit=2)
    cmd = uppercase(parts[1])
    arg = length(parts) == 2 ? strip(parts[2]) : ""
    cmd in ("EXIT", "QUIT") && return (["OK: до встречи!"], true)

    lock(lib.lock) do
        if cmd == "ADD"
            fields = split(arg, '|'; limit=2)
            length(fields) != 2 && return (["ERROR: формат: ADD <автор> | <название>"], false)
            author, title = String(strip(fields[1])), String(strip(fields[2]))
            (isempty(author) || isempty(title)) && return (["ERROR: автор и название не должны быть пустыми."], false)
            b = Book(lib.next_id, author, title, false)
            push!(lib.books, b)
            lib.next_id += 1
            return (["OK: добавлена [$(b.id)] $(b.author) - $(b.title)"], false)
        elseif cmd == "LIST"
            isempty(lib.books) && return (["Список книг пуст."], false)
            unread = count(b -> !b.done, lib.books)
            out = ["Список книг (всего: $(length(lib.books)), непрочитано: $unread):"]
            for b in lib.books
                mark = b.done ? "[x]" : "[ ]"
                push!(out, "  [$(b.id)] $mark $(b.author) - $(b.title)")
            end
            return (out, false)
        elseif cmd == "DONE"
            id = tryparse(Int, arg)
            (id === nothing || id <= 0) && return (["ERROR: формат: DONE <id> (положительное число)"], false)
            idx = findfirst(b -> b.id == id, lib.books)
            idx === nothing && return (["ERROR: книга с id=$id не найдена."], false)
            b = lib.books[idx]
            b.done && return (["OK: книга [$id] уже отмечена как прочитанная."], false)
            b.done = true
            return (["OK: прочитано [$(b.id)] $(b.author) — $(b.title)"], false)
        elseif cmd == "DELETE"
            id = tryparse(Int, arg)
            (id === nothing || id <= 0) && return (["ERROR: формат: DELETE <id> (положительное число)"], false)
            idx = findfirst(b -> b.id == id, lib.books)
            idx === nothing && return (["ERROR: книга с id=$id не найдена."], false)
            b = lib.books[idx]
            deleteat!(lib.books, idx)
            return (["OK: удалена [$(b.id)] $(b.author) — $(b.title)"], false)
        elseif cmd == "RANDOM"
            unread = filter(b -> !b.done, lib.books)
            isempty(unread) && return (["OK: непрочитанных книг не осталось!"], false)
            b = rand(unread)
            return (["OK: советуем прочитать [$(b.id)] $(b.author) — $(b.title)"], false)
        else
            return (["ERROR: неизвестная команда '$cmd'. Доступно: ADD, LIST, DONE, DELETE, RANDOM, EXIT"], false)
        end
    end
end

function handle_client(sock::TCPSocket, lib::Library)
    label = try
        ip, port = getpeername(sock)
        "$ip:$(Int(port))"
    catch
        "клиент"
    end
    println("[+] Подключился $label"); flush(stdout)
    try
        while !eof(sock)
            lines, should_close = handle_command(readline(sock), lib)
            for l in lines
                println(sock, l)
            end
            println(sock, "END")
            should_close && break
        end
    catch e
        e isa Base.IOError || println(stderr, "[!] Ошибка ($label): ", e)
    finally
        isopen(sock) && close(sock)
        println("[-] Отключён $label"); flush(stdout)
    end
end

function main()
    Base.exit_on_sigint(false)
    host = ip"127.0.0.1"
    port = if length(ARGS) >= 1
        p = tryparse(Int, ARGS[1])
        if p === nothing || !(1 <= p <= 65535)
            println(stderr, "Ошибка: порт должен быть числом от 1 до 65535.")
            return
        end
        p
    else
        4002
    end

    server = try
        listen(host, port)
    catch e
        if e isa Base.IOError
            msg = lowercase(e.msg)
            if occursin("address already in use", msg) || occursin("eaddrinuse", msg)
                alt_port = port < 65535 ? port + 1 : 4001
                println(stderr, "Ошибка: порт $port уже занят (возможно, запущен другой server.jl).")
                println(stderr, "Остановите старый процесс (Ctrl+C или kill PID) либо укажите другой порт: julia server.jl $alt_port")
            else
                println(stderr, "Не удалось запустить сервер на $host:$port: $(e.msg)")
            end
            return
        end
        rethrow()
    end

    lib = make_library()
    println("Сервер каталога книг запущен на $host:$port (Ctrl+C для остановки)"); flush(stdout)
    try
        while true
            let sock = accept(server)
                @async handle_client(sock, lib)
            end
        end
    catch e
        e isa InterruptException ? println("\nСервер остановлен.") : rethrow()
    finally
        close(server)
    end
end

main()
