% Базовый случай: пустой список
subsets([], [[]]).

% Рекурсивный шаг: находим подмножества хвоста и добавляем голову H
subsets([H|T], Result) :-
    subsets(T, SubT),
    add_head(H, SubT, WithH),
    append(SubT, WithH, Result).

% Приписывает элемент H в начало каждого подсписка
add_head(_, [], []).
add_head(H, [S|Rest], [[H|S]|RestWithH]) :-
    add_head(H, Rest, RestWithH).

:- initialization(main).

main :-
    Input = [1, 2, 3],
    subsets(Input, AllSubsets),
    length(AllSubsets, Count),
    format('Входной список: ~w~n', [Input]),
    format('Всего подмножеств: ~w~n', [Count]),
    format('Результат: ~w~n', [AllSubsets]),
    halt.
