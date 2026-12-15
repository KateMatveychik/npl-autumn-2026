; Селекторы узла бинарного дерева: (значение левое-поддерево правое-поддерево)
(define (node-val tree) (car tree))
(define (node-left tree) (cadr tree))
(define (node-right tree) (caddr tree))

; Проверка, является ли узел листом
(define (leaf? tree)
  (and (null? (node-left tree))
       (null? (node-right tree))))

; Проверка наличия пути от корня до листа с суммой target-sum
(define (has-path-sum root target-sum)
  (cond
    ((null? root) #f)
    ((leaf? root) (= (node-val root) target-sum))
    (else
     (let ((rem (- target-sum (node-val root))))
       (or (has-path-sum (node-left root) rem)
           (has-path-sum (node-right root) rem))))))

; Тестовое дерево из примера LeetCode 112
(define sample-tree
  '(5
    (4 (11 (7 () ()) (2 () ())) ())
    (8 (13 () ()) (4 () (1 () ())))))

; Запуск проверок
(display "Тест 1 (target = 22, путь 5->4->11->2): ")
(display (has-path-sum sample-tree 22))
(newline)

(display "Тест 2 (target = 20, пути нет): ")
(display (has-path-sum sample-tree 20))
(newline)

(display "Тест 3 (пустое дерево, target = 0): ")
(display (has-path-sum '() 0))
(newline)
