-- Консольный тренажёр слов (Задача 3.2, Lua)

local function trim(s)
    if not s then return "" end
    s = s:gsub("^\xEF\xBB\xBF", "") -- убираем UTF-8 BOM, если он есть
    return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function prompt(msg)
    io.write(msg)
    io.flush()
    return io.read()
end

-- Встроенный string.lower в Lua работает только с ASCII,
-- поэтому для кириллицы и диакритики переводим кодовые точки через utf8.
local function utf8_lower(s)
    local ok, out = pcall(function()
        local chars = {}
        for _, cp in utf8.codes(s) do
            if cp >= 0x41 and cp <= 0x5A then
                cp = cp + 0x20 -- ASCII A-Z
            elseif cp >= 0x410 and cp <= 0x42F then
                cp = cp + 0x20 -- кириллица А-Я
            elseif cp == 0x401 then
                cp = 0x451 -- Ё -> ё
            elseif cp >= 0xC0 and cp <= 0xDE and cp ~= 0xD7 then
                cp = cp + 0x20 -- латиница со значками
            elseif cp == 0x0152 then
                cp = 0x0153 
            end
            chars[#chars + 1] = utf8.char(cp)
        end
        return table.concat(chars)
    end)
    return ok and out or s:lower()
end

local function normalize(s)
    local res = utf8_lower(trim(s)):gsub("%s+", " ")
    -- Считаем «ё» и «е» равнозначными при проверке русского ответа
    res = res:gsub("\xD1\x91", "\xD0\xB5")
    return res
end

local function split_variants(text)
    local list = {}
    for part in text:gmatch("[^/]+") do
        local clean = trim(part)
        if clean ~= "" then
            list[#list + 1] = clean
        end
    end
    return list
end

local function pad_right(s, width)
    local len = utf8.len(s) or #s
    if len >= width then
        return s .. " "
    end
    return s .. string.rep(" ", width - len)
end

local function make_hint(answer)
    local first_part = trim(answer:match("^([^/]+)") or answer)
    local len = utf8.len(first_part)
    if not len or len == 0 then
        return "?"
    end
    local next_pos = utf8.offset(first_part, 2)
    local first_char = next_pos and first_part:sub(1, next_pos - 1) or first_part
    return string.format("%s… (%d симв.)", first_char, len)
end

local function is_correct(user_answer, expected_field)
    local user_norm = normalize(user_answer)
    if user_norm == "" then
        return false
    end
    for _, variant in ipairs(split_variants(expected_field)) do
        if user_norm == normalize(variant) then
            return true
        end
    end
    return false
end

local function shuffle(items)
    local copy = {}
    for i = 1, #items do
        copy[i] = items[i]
    end
    for i = #copy, 2, -1 do
        local j = math.random(1, i)
        copy[i], copy[j] = copy[j], copy[i]
    end
    return copy
end

local function load_words(path)
    local fh, err = io.open(path, "r")
    if not fh then
        io.stderr:write("Не удалось открыть словарь '" .. path .. "': " .. tostring(err) .. "\n")
        os.exit(1)
    end

    local words = {}
    local line_num = 0
    for raw_line in fh:lines() do
        line_num = line_num + 1
        local line = trim(raw_line)
        if line ~= "" and line:sub(1, 1) ~= "#" then
            local left, right = line:match("^([^;]+);(.+)$")
            if left and right then
                local w = trim(left)
                local tr = trim(right)
                if w ~= "" and tr ~= "" then
                    words[#words + 1] = { word = w, translation = tr }
                end
            else
                io.stderr:write(string.format(
                    "Пропущена строка %d (нет разделителя ';'): %s\n", line_num, line
                ))
            end
        end
    end
    fh:close()

    if #words == 0 then
        io.stderr:write("Словарь '" .. path .. "' пуст или не содержит корректных пар.\n")
        os.exit(1)
    end
    return words
end

local function print_dictionary(words)
    print("\n--- Словарь (" .. #words .. " пар) ---")
    local max_len = 0
    for _, entry in ipairs(words) do
        local len = utf8.len(entry.word) or #entry.word
        if len > max_len then max_len = len end
    end
    local col_width = math.max(max_len + 2, 12)
    for i, entry in ipairs(words) do
        print(string.format("%2d. %s- %s", i, pad_right(entry.word, col_width), entry.translation))
    end
end

local function run_round(cards, mode, ask_count)
    local pool = shuffle(cards)
    local count = #pool

    if ask_count then
        local n_raw = prompt(string.format("Сколько слов проверить? [Enter - все %d]: ", #pool))
        if n_raw == nil then return {} end
        local n_str = trim(n_raw)
        if n_str ~= "" then
            local n = tonumber(n_str)
            if n and n >= 1 then
                count = math.min(math.floor(n), #pool)
            else
                print("Некорректное число - будут использованы все слова.")
            end
        end
    end

    local correct = 0
    local answered = 0
    local mistakes = {}
    local stopped = false

    for idx = 1, count do
        local card = pool[idx]
        local ask_foreign
        if mode == "1" then
            ask_foreign = true
        elseif mode == "2" then
            ask_foreign = false
        else
            ask_foreign = (math.random(1, 2) == 1)
        end

        local dir = ask_foreign and "ориг. -> рус." or "рус. -> ориг."
        local question = ask_foreign and card.word or card.translation
        local expected = ask_foreign and card.translation or card.word

        print(string.format("\n[%d/%d] (%s) %s", idx, count, dir, question))

        while true do
            local raw = prompt("  Ответ (? - подсказка, q - стоп): ")
            if raw == nil then
                stopped = true
                break
            end
            local ans = trim(raw)
            if ans == "?" then
                print("  Подсказка: " .. make_hint(expected))
            elseif utf8_lower(ans) == "q" then
                stopped = true
                break
            else
                answered = answered + 1
                if is_correct(ans, expected) then
                    correct = correct + 1
                    local variants = split_variants(expected)
                    if #variants > 1 then
                        print("  Верно! (все варианты: " .. expected .. ")")
                    else
                        print("  Верно!")
                    end
                else
                    mistakes[#mistakes + 1] = card
                    print("  Неверно. Правильно: " .. expected)
                end
                break
            end
        end

        if stopped then break end
    end

    if answered == 0 then
        print("\nРаунд прерван до первого ответа.")
        return {}
    end

    local pct = (correct * 100) / answered
    print(string.format("\n=== Итоги раунда: верно %d из %d (%.1f%%) ===", correct, answered, pct))
    if #mistakes > 0 then
        print("Ошибки:")
        for _, m in ipairs(mistakes) do
            print("  " .. m.word .. " - " .. m.translation)
        end
    else
        print("Отлично, ни одной ошибки!")
    end

    return mistakes
end

local function main()
    math.randomseed(os.time())
    io.stdout:setvbuf("no")

    local dict_path = (arg and arg[1]) or "words.txt"
    local words = load_words(dict_path)
    print(string.format("Загружен словарь '%s' (пар: %d).", dict_path, #words))

    while true do
        print("\n=== Консольный тренажёр слов (Lua) ===")
        print("1 - Оригинал → перевод")
        print("2 - Перевод → оригинал")
        print("3 - Смешанный режим")
        print("4 - Показать весь словарь")
        print("0 - Выход")

        local choice = prompt("Выберите режим: ")
        if choice == nil then
            print("\nВыход.")
            break
        end
        choice = trim(choice)

        if choice == "0" then
            print("До встречи!")
            break
        elseif choice == "4" then
            print_dictionary(words)
        elseif choice == "1" or choice == "2" or choice == "3" then
            local mistakes = run_round(words, choice, true)
            while #mistakes > 0 do
                local retry_raw = prompt(
                    string.format("\nПовторить ошибочные слова (%d)? (y/n): ", #mistakes)
                )
                if retry_raw == nil then break end
                local retry = utf8_lower(trim(retry_raw))
                if retry ~= "y" and retry ~= "д" then
                    break
                end
                mistakes = run_round(mistakes, choice, false)
            end
        else
            print("Неизвестный пункт меню. Введите число от 0 до 4.")
        end
    end
end

main()
