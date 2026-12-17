defmodule TelemetryMonitor do
  # Пороги аномалий (высота - фут, скорость - миль/ч), окно скачка (мин) и число замеров
  @alt_max 45_000
  @alt_min 3_000
  @alt_jump 20_000
  @mph_max 580
  @mph_min 150
  @mph_jump 200
  @max_dt 60
  @runs 10

  def main do
    streams = load_streams(Path.expand("aircraft-data_nov_dec.csv", __DIR__))
    n = System.schedulers_online()

    {t1, {sum1, a1}} = bench(split(streams, 1))
    {tn, {sumn, an}} = bench(split(streams, n))
    s1 = merge_stats(sum1)
    sn = merge_stats(sumn)
    same = length(a1) == length(an) and s1.alt.n == sn.alt.n and
           abs(s1.alt.mean - sn.alt.mean) < 1.0e-6 and abs(s1.mph.mean - sn.mph.mean) < 1.0e-6
    thresh = Enum.count(an, fn {kind, _, _} -> kind == :threshold end)

    IO.puts("Замеров: #{sn.alt.n} | бортов: #{length(streams)}")
    IO.puts("Высота (фут):   min=#{sn.alt.min}, mean=#{fmt(sn.alt.mean)}, std=#{fmt(sn.alt.std)}, max=#{sn.alt.max}")
    IO.puts("Скорость (м/ч): min=#{sn.mph.min}, mean=#{fmt(sn.mph.mean)}, std=#{fmt(sn.mph.std)}, max=#{sn.mph.max}")
    IO.puts("Аномалий: #{length(an)} (порог: #{thresh}, скачок <=#{@max_dt} мин: #{length(an) - thresh})")
    an |> Enum.sort_by(&elem(&1, 1), :desc) |> Enum.take(3) |> Enum.each(fn {_, _, msg} -> IO.puts("  #{msg}") end)
    IO.puts("\nПроцессов: #{n} | совпадение: #{same}")
    IO.puts("Время (1 процесс):  #{fmt(t1)} мс")
    IO.puts("Время (#{n} процессов): #{fmt(tn)} мс")
    IO.puts("Ускорение: #{fmt(t1 / tn)}x")
  end

  # Группируем по борту и сортируем по времени (в минутах от 01.01.2022)
  defp load_streams(path) do
    [_header | lines] = path |> File.read!() |> String.split(["\r\n", "\n"], trim: true)

    lines
    |> Enum.map(fn line ->
      [flight, tail, _, _, alt, _, _, _, _, _, _, _, mph, spotted] = String.split(line, ",")
      [date, time] = String.split(spotted, " ")
      [mo, d, y] = date |> String.split("/") |> Enum.map(&String.to_integer/1)
      [h, mi] = time |> String.split(":") |> Enum.map(&String.to_integer/1)
      ts = NaiveDateTime.diff(NaiveDateTime.new!(2000 + y, mo, d, h, mi, 0), ~N[2022-01-01 00:00:00], :minute)
      label = if flight == "", do: tail, else: flight
      {tail, %{flight: label, ts: ts, time: spotted, alt: String.to_integer(alt), mph: String.to_integer(mph)}}
    end)
    |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))
    |> Enum.map(fn {tail, recs} -> {tail, Enum.sort_by(recs, & &1.ts)} end)
  end

  # Раздаём борты по убыванию числа замеров по кругу - так нагрузка ровнее
  defp split(streams, n) do
    streams
    |> Enum.sort_by(fn {_, recs} -> -length(recs) end)
    |> Enum.with_index()
    |> Enum.group_by(fn {_, i} -> rem(i, n) end, fn {s, _} -> s end)
    |> Map.values()
  end

  # Один прогревочный прогон, затем среднее время по @runs запускам
  defp bench(chunks) do
    _warmup = run_once(chunks)
    {times, last} = Enum.map_reduce(1..@runs, nil, fn _, _ ->
      t0 = System.monotonic_time(:microsecond)
      res = run_once(chunks)
      {System.monotonic_time(:microsecond) - t0, res}
    end)
    {Enum.sum(times) / @runs / 1000.0, last}
  end

  # Запускаем лёгкие процессы; текущий процесс (self()) выступает диспетчером
  defp run_once(chunks) do
    me = self()
    Enum.each(chunks, fn chunk -> spawn(fn -> worker(chunk, me) end) end)
    collect(length(chunks), [], [])
  end

  # Ждём по одному :summary от каждого процесса (все его :alert приходят раньше)
  defp collect(0, sums, alerts), do: {sums, alerts}
  defp collect(left, sums, alerts) do
    receive do
      {:alert, a} -> collect(left, sums, [a | alerts])
      {:summary, s} -> collect(left - 1, [s | sums], alerts)
    end
  end

  # Обходим свои борты: аномалии шлём сразу, накопленную статистику — в конце
  defp worker(chunk, dispatcher) do
    stats = Enum.reduce(chunk, %{alt: {0, nil, nil, 0, 0}, mph: {0, nil, nil, 0, 0}}, fn {tail, recs}, st ->
      {st2, _} = Enum.reduce(recs, {st, nil}, fn r, {acc, prev} ->
        Enum.each(alerts_for(tail, prev, r), &send(dispatcher, {:alert, &1}))
        {%{alt: upd(acc.alt, r.alt), mph: upd(acc.mph, r.mph)}, r}
      end)
      st2
    end)
    send(dispatcher, {:summary, stats})
  end

  # Пороги проверяем на каждой записи, резкие скачки - при интервале (0; @max_dt] мин
  defp alerts_for(tail, prev, r) do
    dt = if prev, do: r.ts - prev.ts, else: 0
    in_win = dt > 0 and dt <= @max_dt
    [
      if(r.alt > @alt_max or r.alt < @alt_min, do: {:threshold, r.alt, "#{r.flight} (#{tail}) [#{r.time}]: alt=#{r.alt} фут"}),
      if(r.mph > @mph_max or r.mph < @mph_min, do: {:threshold, r.mph, "#{r.flight} (#{tail}) [#{r.time}]: mph=#{r.mph} миль/ч"}),
      if(in_win and abs(r.alt - prev.alt) > @alt_jump, do: {:jump, abs(r.alt - prev.alt), "#{r.flight} (#{tail}) [#{r.time}]: Δalt=#{r.alt - prev.alt} фут за #{dt} мин"}),
      if(in_win and abs(r.mph - prev.mph) > @mph_jump, do: {:jump, abs(r.mph - prev.mph), "#{r.flight} (#{tail}) [#{r.time}]: Δmph=#{r.mph - prev.mph} миль/ч за #{dt} мин"})
    ] |> Enum.reject(&is_nil/1)
  end

  # Аккумулятор статистики: {кол-во, min, max, сумма, сумма квадратов}
  defp upd({0, _, _, _, _}, v), do: {1, v, v, v, v * v}
  defp upd({c, mn, mx, s, sq}, v), do: {c + 1, min(mn, v), max(mx, v), s + v, sq + v * v}

  # Склеиваем статистику всех процессов и считаем итоговые mean и std
  defp merge_stats(sums) do
    Enum.reduce(sums, %{alt: {0, nil, nil, 0, 0}, mph: {0, nil, nil, 0, 0}}, fn st, acc ->
      %{alt: merge(acc.alt, st.alt), mph: merge(acc.mph, st.mph)}
    end)
    |> Map.new(fn {k, {c, mn, mx, s, sq}} ->
      mean = s / c
      {k, %{n: c, min: mn, max: mx, mean: mean, std: :math.sqrt(max(0.0, sq / c - mean * mean))}}
    end)
  end

  defp merge({0, _, _, _, _}, b), do: b
  defp merge(a, {0, _, _, _, _}), do: a
  defp merge({c1, mn1, mx1, s1, sq1}, {c2, mn2, mx2, s2, sq2}), do: {c1 + c2, min(mn1, mn2), max(mx1, mx2), s1 + s2, sq1 + sq2}

  defp fmt(v), do: :erlang.float_to_binary(v * 1.0, decimals: 2)
end

TelemetryMonitor.main()
