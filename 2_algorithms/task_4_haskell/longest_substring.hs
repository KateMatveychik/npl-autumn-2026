-- Поиск длины самой длинной подстроки без повторяющихся символов
lengthOfLongestSubstring :: String -> Int
lengthOfLongestSubstring s = go s [] 0
  where
    -- Базовый случай: символы закончились, возвращаем найденный максимум
    go :: String -> String -> Int -> Int
    go [] _ best = best
    -- Рекурсивный шаг: обновляем окно уникальных символов и максимум длины
    go (c:cs) window best =
      let newWindow = c : takeWhile (/= c) window
          newBest   = max best (length newWindow)
      in go cs newWindow newBest

-- Точка входа и запуск тестовых примеров
main :: IO ()
main = do
  putStrLn ("Test 1 (\"abcabcbb\"): " ++ show (lengthOfLongestSubstring "abcabcbb"))
  putStrLn ("Test 2 (\"bbbbb\"):    " ++ show (lengthOfLongestSubstring "bbbbb"))
  putStrLn ("Test 3 (\"pwwkew\"):   " ++ show (lengthOfLongestSubstring "pwwkew"))
  putStrLn ("Test 4 (\"\"):         " ++ show (lengthOfLongestSubstring ""))
