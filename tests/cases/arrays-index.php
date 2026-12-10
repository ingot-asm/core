<?php
// V1: the array key index (built at 8 entries). Lookups, overwrites and
// key normalisation through it; writers that change entries behind it
// (truncate, take over entries, copy-on-write); and scale (O(n) not O(n^2)).
(function () { $a = []; for ($i = 0; $i < 20; $i++) { $a['k' . $i] = $i; } $a['k3'] = 'x'; $a['k19'] = 'y'; return [count($a), $a['k3'], $a['k19'], $a['k0'], isset($a['k20'])]; })();
(function () { $a = []; for ($i = -10; $i < 10; $i++) { $a[$i * 1000003] = $i; } return [count($a), $a[-10000030], $a[9000027], array_key_exists(5, $a), $a[0]]; })();
(function () { $a = []; for ($i = 0; $i < 30; $i++) { $a[(string) $i] = $i; } $a[7] = 'int'; $a['07'] = 'str'; $a[true] = 'bool'; $a[2.0] = 'float'; $a[''] = 'empty'; return [count($a), $a['7'], $a['07'], $a[1], $a[2], $a[''], array_slice(array_keys($a), 28)]; })();
(function () { $a = []; for ($i = 0; $i < 16; $i++) { $a[] = $i; } $a['x'] = 1; $a[] = 'next'; $a[100] = 'h'; $a[] = 'after'; return [count($a), array_slice(array_keys($a), 15)]; })();
(function () { $a = []; for ($i = 0; $i < 12; $i++) { $a['k' . $i] = $i; } $b = $a; $b['k5'] = 'b'; $b['new'] = 'n'; $a['k6'] = 'a'; return [count($a), count($b), $a['k5'], $b['k5'], $a['k6'], $b['k6'], isset($a['new']), $b['new']]; })();
(function () { $a = []; for ($i = 0; $i < 12; $i++) { $a['k' . $i] = $i; } $f = function ($x) { $x['k1'] = 'in'; $x['z'] = 1; return $x; }; $b = $f($a); return [$a['k1'], $b['k1'], isset($a['z']), $b['z']]; })();
(function () { $c = collect(); for ($i = 0; $i < 12; $i++) { $c->put('k' . $i, $i); } $c->forget('k3'); $c->put('k3', 'back'); $c->put('k4', 'four'); return [$c->count(), $c->get('k3'), $c->get('k4'), $c->has('k11'), $c->keys()->last()]; })();
(function () { $c = collect(range(0, 19)); $c->pop(); $c->pop(); $c->push('p'); $c->shift(); $c->push('q'); return [$c->count(), $c->get(17), $c->get(18), $c->first(), $c->search('q')]; })();
(function () { $c = collect(['a' => 1, 'b' => 2, 'c' => 3, 'd' => 4, 'e' => 5, 'f' => 6, 'g' => 7, 'h' => 8, 'i' => 9]); $p = $c->pull('e'); $c->put('j', 10); $c->put('e', 'again'); return [$p, $c->count(), $c->get('e'), $c->get('j'), $c->keys()->all()]; })();
(function () { $c = collect(range(1, 12))->keyBy(fn ($x) => 'id' . $x); $c = $c->except(['id3', 'id4', 'id5']); $c->put('id4', 'x'); return [$c->count(), $c->keys()->last(), $c->get('id4'), $c->get('id1'), $c->has('id3')]; })();
(function () { $a = []; for ($i = 0; $i < 40; $i++) { $a['k' . ($i % 10)] = $i; } return $a; })();
(function () { $a = json_decode('{"a":1,"b":2,"c":3,"d":4,"e":5,"f":6,"g":7,"h":8,"i":9,"j":10}', true); $a['e'] = 'E'; $a['k'] = 11; return [count($a), $a['e'], $a['j'], $a['k']]; })();
(function () { $a = []; foreach (range(100, 140) as $i => $v) { $a[$v] = $i; } $m = array_map(fn ($x) => $x * 2, $a); $f = array_filter($a, fn ($x) => $x % 3 == 0); return [count($m), $m[120], count($f), $f[130], isset($f[131])]; })();
(function () { $o = []; foreach (range(1, 200000) as $i) { $o['k' . $i] = $i; } foreach (range(1, 200000, 7) as $i) { $o['k' . $i] = -$i; } return [count($o), $o['k1'], $o['k8'], $o['k200000'], array_sum($o)]; })();
(function () { $o = []; foreach (range(1, 200000) as $i) { $o[$i * 3] = $i; } return [count($o), $o[3], $o[600000], isset($o[4])]; })();
count(array_map(fn ($x) => $x + 1, range(1, 200000)));
count(array_filter(range(1, 200000), fn ($x) => $x % 2));
collect(range(1, 200000))->map(fn ($x) => $x * 2)->filter(fn ($x) => $x % 3 == 0)->count();
