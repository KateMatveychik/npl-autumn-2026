(* Поиск наименьшего пропущенного положительного целого числа *)
let first_missing_positive nums =
  let arr = Array.of_list nums in
  let n = Array.length arr in

  (* Рекурсивно ставим каждое число v из диапазона [1; n] на индекс v - 1 *)
  let rec place i =
    if i < n then begin
      let v = arr.(i) in
      if v >= 1 && v <= n && arr.(v - 1) <> v then begin
        arr.(i) <- arr.(v - 1);
        arr.(v - 1) <- v;
        place i
      end else
        place (i + 1)
    end
  in
  place 0;

  (* Ищем первый индекс, на котором стоит «чужое» число *)
  let rec find i =
    if i >= n then n + 1
    else if arr.(i) <> i + 1 then i + 1
    else find (i + 1)
  in
  find 0

(* Запуск тестовых примеров с LeetCode 41 *)
let () =
  Printf.printf "Test 1 ([1; 2; 0]):         %d\n" (first_missing_positive [1; 2; 0]);
  Printf.printf "Test 2 ([3; 4; -1; 1]):     %d\n" (first_missing_positive [3; 4; -1; 1]);
  Printf.printf "Test 3 ([7; 8; 9; 11; 12]): %d\n" (first_missing_positive [7; 8; 9; 11; 12]);
  Printf.printf "Test 4 ([1; 2; 3]):         %d\n" (first_missing_positive [1; 2; 3]);
  Printf.printf "Test 5 ([]):                %d\n" (first_missing_positive [])
