# Preflight and postflight for the dress on a body, built on sinew-mocap/measure (measure_guest: the named rings and
# the torso tape at any height) and the geodesic rope (V-Sekai-fire/interactor-geodesiac-path, flip_geodesics: a
# closed loop through the ring's vertices, straightened to a geodesic, the tape a tailor would read).
#
#   elixir bodies/flight.exs pre  <body> <dress.json> [--plant]   before the build, from the dress's rings
#   elixir bodies/flight.exs post <body> <dress.obj>  [--plant]   after it, on the built dress (dress.gd --postflight-out)
#
# Both measure the body's girths with the rope at the guest's named rings (waist, underbust, bust, hips, neck_w).
# pre:  every 5 mm down each torso part, the body's tape (its guest loop, within the shoulders) must lie inside the
#       part's inner wall (the ring moved WALL in); the arm must lie inside each sleeve's inner wall; and at each named
#       ring the dress ring must be longer than the rope (ease > 0). --plant moves every ring 10 mm in: must fail.
# post: along each body tape (the rope's polyline), rays out from the tape's axis meet the built dress's innermost wall:
#       the clearance at every tape point must be >= 0 (no clip), and the ease is the dress's girth along the tape minus
#       the body's. --plant scales the dress 0.9 about the body's axis: must fail.
# Exit 0 when clear, 1 when not. MEASURE_GUEST: measure_guest; ROPE: flip_geodesics.
defmodule Flight do
  @wall 2.5
  @torso ~w(Bodice Collar Peplum Overskirt)
  @named ~w(waist underbust bust hips neck_w)
  @data Path.expand("data", __DIR__)

  def main([mode, body, file | rest]) do
    plant = "--plant" in rest
    guest = System.get_env("MEASURE_GUEST") || halt("set MEASURE_GUEST")
    rope = System.get_env("ROPE") || "/mnt/fire/3-interactor/interactor-geodesiac-path/build/bin/flip_geodesics"
    msh = Path.join(@data, body <> ".msh")
    obj = Path.join(@data, body <> ".obj")
    {measured, 0} = System.cmd(guest, ["measure", msh])
    lines = String.split(measured, "\n")
    fields = for "F\t" <> r <- lines, [_, n, _, _, v | _] = String.split(r, "\t"), v != "pending", into: %{}, do: {n, num(v)}
    rings = for "R\t" <> r <- lines, [n, z, ids] = String.split(r, "\t"), n in @named, do: {n, num(z), ids}
    Process.put(:rings, rings); Process.put(:body_obj, obj)
    girth = for {n, z, ids} <- rings, into: %{}, do: {n, {z, rope_len(rope, obj, ids)}}
    IO.puts("#{mode}flight #{body}#{if plant, do: " (planted)", else: ""}: body girths by the rope " <>
      Enum.map_join(@named, ", ", fn n -> case girth[n] do {_, l} -> "#{n} #{f1(l / 10)} cm"; _ -> "#{n} -" end end))
    rows = case mode do
      "pre" -> pre(file, plant, guest, msh, obj, fields, girth)
      "post" -> post(file, plant, rope)
    end
    for r <- rows, do: IO.puts("  " <> r.line)
    bad = Enum.filter(rows, &(not &1.ok))
    IO.puts(if bad == [], do: "CLEAR", else: "NOT CLEAR: " <> Enum.map_join(bad, ", ", & &1.name))
    System.halt(if bad == [], do: 0, else: 1)
  end

  def main(_), do: halt("usage: flight.exs pre|post <body> <dress.json|dress.obj> [--plant]")

  defp halt(m), do: (IO.puts(:stderr, m); System.halt(2))
  defp num(s), do: s |> String.trim() |> Float.parse() |> elem(0)
  defp f1(x), do: :erlang.float_to_binary(x * 1.0, decimals: 1)

  # The rope: a closed geodesic through the ring's vertices (mm), straightened until no turn exceeds 10 degrees or no
  # flip shortens it; its length, mm.
  defp rope_len(rope, obj, ids) do
    {out, _} = System.cmd(rope, [obj, "--measure-loop=" <> ids, "--units-scale=1000", "--measure-loop-adaptive-shorten=10"], stderr_to_stdout: true)
    len = fn key -> case Regex.run(~r/^#{key} ([0-9.eE+-]+)/m, out) do [_, v] -> num(v); _ -> nil end end
    len.("ADAPTIVE_SHORTEN_LENGTH") || len.("DELAUNAY_LENGTH")
  end

  defp obj_vertices(path) do
    for "v " <> r <- File.stream!(path) |> Enum.map(&String.trim_trailing/1) do
      [x, y, z] = r |> String.split(" ") |> Enum.map(&num/1)
      {x * 1000, y * 1000, z * 1000}
    end |> List.to_tuple()
  end

  # ---- pre ----
  defp pre(file, plant, guest, msh, obj, fields, girth) do
    parts = file |> File.read!() |> JSON.decode!() |> Map.fetch!("parts") |> Enum.map(fn p -> if plant, do: shrink_part(p, 10), else: p end)
    half = fields["shoulder_w"] / 200 * 1000
    verts = obj_vertices(obj)
    torso = Enum.filter(parts, &(&1["name"] in @torso))
    heights = torso |> Enum.flat_map(&samples/1) |> Enum.map(&elem(&1, 0)) |> Enum.uniq() |> Enum.sort()
    {taped, 0} = System.cmd(guest, ["tape", msh, Enum.map_join(heights, ",", &:erlang.float_to_binary(&1 / 1000, decimals: 6))])
    tapes = for "T\t" <> r <- String.split(taped, "\n"), [z, _len, ids] = String.split(r, "\t"), ids != "", into: %{} do
      pts = ids |> String.split(",") |> Enum.map(&elem(verts, String.to_integer(&1))) |> Enum.filter(fn {x, _, _} -> abs(x) <= half end)
      {round(num(z) * 1000), pts}
    end
    clips = Enum.map(torso, fn part ->
      worst = for {z, ring} <- samples(part), pts = Map.get(tapes, z, []), pts != [], reduce: 0.0 do
        w -> inner = inset(ring, @wall); max(w, pts |> Enum.map(fn {x, y, _} -> outside({x, y}, inner) end) |> Enum.max())
      end
      %{name: part["name"], ok: worst == 0, line: "#{String.pad_trailing(part["name"], 10)} body tape outside the inner wall by #{f1(worst)} mm"}
    end)
    sleeves = parts |> Enum.filter(&Map.has_key?(&1, "channel")) |> Enum.map(fn s ->
      w = sleeve_clip(s, verts, half)
      %{name: s["name"], ok: w <= 0, line: "#{String.pad_trailing(s["name"], 10)} arm outside the inner wall by #{f1(max(w, 0.0))} mm"}
    end)
    ease = for {n, {z, len}} <- girth, len != nil, part = covering(torso, z * 1000), part != nil do
      ring = ring_at(part, z * 1000)
      e = perimeter(ring) - len
      %{name: "ease@" <> n, ok: e > 0, line: "ease at #{String.pad_trailing(n, 10)} #{f1(e / 10)} cm (#{part["name"]} ring #{f1(perimeter(ring) / 10)} cm, rope #{f1(len / 10)} cm)"}
    end
    clips ++ sleeves ++ ease
  end

  defp shrink_part(p, d), do: p |> Map.update!("rings", fn rs -> Enum.map(rs, &shrink(&1, d)) end)

  defp centre(ring), do: (n = length(ring); Enum.reduce(ring, [0, 0, 0], fn p, acc -> Enum.zip_with(p, acc, &(&1 + &2)) end) |> Enum.map(&(&1 / n)))
  defp shrink(ring, d) do
    [cx, cy, _] = centre(ring)
    Enum.map(ring, fn [x, y, z] -> l = max(:math.sqrt((x - cx) ** 2 + (y - cy) ** 2), 1.0e-9); k = max(0.0, 1 - d / l); [cx + (x - cx) * k, cy + (y - cy) * k, z] end)
  end

  # The part's ring every 5 mm down it (rows are ruled, so linear between rows), as {z mm, [{x, y}]}.
  defp samples(part) do
    part["rings"] |> Enum.chunk_every(2, 1, :discard) |> Enum.flat_map(fn [a, b] ->
      za = Enum.at(hd(a), 2); zb = Enum.at(hd(b), 2)
      n = max(1, round(abs(za - zb) / 5))
      for k <- 0..n, do: (t = k / n; {round(za + (zb - za) * t), lerp(a, b, t)})
    end)
  end
  defp lerp(a, b, t), do: Enum.zip_with(a, b, fn [x0, y0, _], [x1, y1, _] -> {x0 + (x1 - x0) * t, y0 + (y1 - y0) * t} end)
  defp covering(parts, z), do: Enum.find(parts, fn p -> zs = Enum.map(p["rings"], &Enum.at(hd(&1), 2)); z >= Enum.min(zs) and z <= Enum.max(zs) end)
  defp ring_at(part, z) do
    [a, b] = part["rings"] |> Enum.chunk_every(2, 1, :discard) |> Enum.find(fn [a, b] -> za = Enum.at(hd(a), 2); zb = Enum.at(hd(b), 2); z >= min(za, zb) and z <= max(za, zb) end)
    za = Enum.at(hd(a), 2); zb = Enum.at(hd(b), 2)
    lerp(a, b, if(za == zb, do: 0.0, else: (z - za) / (zb - za)))
  end

  defp sleeve_clip(part, verts, half) do
    [p0, p1] = part["arm"]
    d = Enum.zip_with(p1, p0, &(&1 - &2)); len = :math.sqrt(Enum.sum(Enum.map(d, &(&1 * &1)))); u = Enum.map(d, &(&1 / len))
    side = if hd(p0) > 0, do: 1, else: -1
    # The inner wall's inscribed radius: a ring of n points, its nearest vertex times cos(pi / n) (an edge's middle).
    radii = Enum.map(part["rings"], fn r -> c = centre(r); (r |> Enum.map(&dist(&1, c)) |> Enum.min()) * :math.cos(:math.pi() / length(r)) end)
    verts |> Tuple.to_list() |> Enum.filter(fn {x, _, _} -> side * x > half end) |> Enum.reduce(-1.0e9, fn {x, y, z}, worst ->
      w = Enum.zip_with([x, y, z], p0, &(&1 - &2)); t = Enum.sum(Enum.zip_with(w, u, &(&1 * &2))) / len
      if t < 0 or t > 1 do worst else
        r = interp(radii, t) - @wall
        perp = :math.sqrt(max(0.0, Enum.sum(Enum.map(w, &(&1 * &1))) - (t * len) ** 2))
        if perp < r + 60, do: max(worst, perp - r), else: worst
      end
    end)
  end

  defp interp(rs, t), do: (n = length(rs) - 1; i = min(n - 1, trunc(t * n)); f = t * n - i; Enum.at(rs, i) * (1 - f) + Enum.at(rs, i + 1) * f)
  defp dist(a, b), do: :math.sqrt(Enum.sum(Enum.zip_with(a, b, &((&1 - &2) ** 2))))
  defp inset(ring, d) do
    n = length(ring); cx = Enum.sum(Enum.map(ring, &elem(&1, 0))) / n; cy = Enum.sum(Enum.map(ring, &elem(&1, 1))) / n
    Enum.map(ring, fn {x, y} -> l = max(:math.sqrt((x - cx) ** 2 + (y - cy) ** 2), 1.0e-9); k = max(0.0, 1 - d / l); {cx + (x - cx) * k, cy + (y - cy) * k} end)
  end
  defp perimeter(ring), do: Enum.zip(ring, tl(ring) ++ [hd(ring)]) |> Enum.map(fn {{a, b}, {c, e}} -> :math.sqrt((a - c) ** 2 + (b - e) ** 2) end) |> Enum.sum()
  defp outside(p, poly), do: if(inside?(p, poly), do: 0.0, else: Enum.zip(poly, tl(poly) ++ [hd(poly)]) |> Enum.map(fn {a, b} -> seg_dist(p, a, b) end) |> Enum.min())
  defp inside?({x, y}, poly) do
    Enum.zip(poly, tl(poly) ++ [hd(poly)]) |> Enum.reduce(false, fn {{x1, y1}, {x2, y2}}, acc ->
      if (y1 > y) != (y2 > y) and x < (x2 - x1) * (y - y1) / (y2 - y1) + x1, do: not acc, else: acc end)
  end
  defp seg_dist({px, py}, {ax, ay}, {bx, by}) do
    dx = bx - ax; dy = by - ay; l2 = dx * dx + dy * dy
    t = if l2 == 0, do: 0.0, else: max(0.0, min(1.0, ((px - ax) * dx + (py - ay) * dy) / l2))
    :math.sqrt((px - ax - t * dx) ** 2 + (py - ay - t * dy) ** 2)
  end

  # ---- post ----
  # Along each body tape (the rope's straightened polyline), a ray from the tape's centre axis out through each tape
  # point meets the built dress: the first two crossings are the innermost cloth's inner and outer walls. The inner
  # crossing's distance past the body point is the clearance there (negative: the cloth is inside the body). The
  # inner crossings in order make the dress's girth along the tape; ease = that girth - the body's.
  defp post(dress_obj, plant, rope) do
    obj = Process.get(:body_obj)
    {vs, fs} = read_obj(dress_obj)
    vs = Enum.map(vs, fn {x, y, z} -> s = if plant, do: 0.9, else: 1.0; {x * 1000 * s, y * 1000 * s, z * 1000} end) |> List.to_tuple()
    tris = Enum.map(fs, fn {a, b, c} -> {elem(vs, a), elem(vs, b), elem(vs, c)} end)
    for {n, _z, ids} <- Process.get(:rings) do
      {len, poly} = rope_poly(rope, obj, ids)
      {cx, cy} = {Enum.sum(Enum.map(poly, &elem(&1, 0))) / length(poly), Enum.sum(Enum.map(poly, &elem(&1, 1))) / length(poly)}
      hits = Enum.map(poly, fn {x, y, z} = p ->
        d = norm2({x - cx, y - cy})
        ts = tris |> Enum.flat_map(fn t -> ray(t, {cx, cy, z}, d) end) |> Enum.filter(&(&1 > 0)) |> Enum.sort()
        r0 = :math.sqrt((x - cx) ** 2 + (y - cy) ** 2)
        case ts do
          [ti | _] -> {ti - r0, {cx + elem(d, 0) * ti, cy + elem(d, 1) * ti}, p}
          [] -> nil
        end
      end)
      covered = Enum.reject(hits, &is_nil/1)
      if length(covered) < length(poly) do
        %{name: "post@" <> n, ok: true, line: "#{String.pad_trailing(n, 10)} the dress covers #{length(covered)} of #{length(poly)} tape points: not measured"}
      else
        cl = Enum.map(covered, &elem(&1, 0))
        ring = Enum.map(covered, &elem(&1, 1))
        ease = perimeter(ring) - len
        worst = Enum.min(cl)
        %{name: "post@" <> n, ok: worst >= 0,
          line: "#{String.pad_trailing(n, 10)} clearance min #{f1(worst)} mm, median #{f1(Enum.at(Enum.sort(cl), div(length(cl), 2)))} mm; ease #{f1(ease / 10)} cm (dress #{f1(perimeter(ring) / 10)} cm along the tape, body #{f1(len / 10)} cm)"}
      end
    end
  end

  defp norm2({x, y}), do: (l = :math.sqrt(x * x + y * y); {x / l, y / l})

  # Ray from o along the horizontal direction (dx, dy) against triangle t (Moller-Trumbore): the distances it crosses.
  defp ray({{ax, ay, az}, {bx, by, bz}, {qx, qy, qz}}, {ox, oy, oz}, {dx, dy}) do
    e1 = {bx - ax, by - ay, bz - az}; e2 = {qx - ax, qy - ay, qz - az}
    pv = cross({dx, dy, 0.0}, e2); det = dot(e1, pv)
    if abs(det) < 1.0e-12 do [] else
      inv = 1 / det; tv = {ox - ax, oy - ay, oz - az}
      u = dot(tv, pv) * inv
      if u < 0 or u > 1 do [] else
        qv = cross(tv, e1); v = dot({dx, dy, 0.0}, qv) * inv
        if v < 0 or u + v > 1, do: [], else: [dot(e2, qv) * inv]
      end
    end
  end
  defp cross({a, b, c}, {d, e, f}), do: {b * f - c * e, c * d - a * f, a * e - b * d}
  defp dot({a, b, c}, {d, e, f}), do: a * d + b * e + c * f

  # The rope's straightened loop: its length (mm) and its polyline points (mm).
  defp rope_poly(rope, obj, ids) do
    out_json = Path.join(System.tmp_dir!(), "rope-#{System.unique_integer([:positive])}.json")
    {out, _} = System.cmd(rope, [obj, "--measure-loop=" <> ids, "--units-scale=1000", "--measure-loop-adaptive-shorten=10", "--export-path=" <> out_json], stderr_to_stdout: true)
    len = case Regex.run(~r/^ADAPTIVE_SHORTEN_LENGTH ([0-9.eE+-]+)/m, out) do [_, v] -> num(v); _ -> nil end
    file = String.replace_suffix(out_json, ".json", "_adaptive.json")
    [poly | _] = file |> File.read!() |> JSON.decode!()
    File.rm(out_json); File.rm(file)
    {len, Enum.map(poly, fn [x, y, z] -> {x, y, z} end)}
  end

  defp read_obj(path) do
    ls = File.stream!(path) |> Enum.map(&String.trim_trailing/1)
    vs = for "v " <> r <- ls, do: (r |> String.split(" ") |> Enum.map(&num/1) |> List.to_tuple())
    fs = for "f " <> r <- ls, do: (r |> String.split(" ") |> Enum.map(&(String.to_integer(hd(String.split(&1, "/"))) - 1)) |> List.to_tuple())
    {vs, fs}
  end

end

Flight.main(System.argv())
