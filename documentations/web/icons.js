const $=selector=>document.querySelector(selector)
const $$=selector=>Array.from(document.querySelectorAll(selector))
const paths={
 music:'M9 18V5l12-3v13M9 8l12-3M9 18a3 3 0 1 1-6 0 3 3 0 0 1 6 0m12-3a3 3 0 1 1-6 0 3 3 0 0 1 6 0',
 menu:'M3 6h18M3 12h18M3 18h18',
 search:'M16.5 16.5 21 21M18 10.5a7.5 7.5 0 1 1-15 0 7.5 7.5 0 0 1 15 0',
 moon:'M20.5 14A9 9 0 0 1 10 3.4 9 9 0 1 0 20.5 14Z',
 sun:'M16 12a4 4 0 1 1-8 0 4 4 0 1 1 8 0M12 2v2m0 16v2M2 12h2m16 0h2M5 5l1.5 1.5m11 11L19 19M5 19l1.5-1.5m11-11L19 5',
 home:'m3 10 9-7 9 7v10a1 1 0 0 1-1 1h-5v-7H9v7H4a1 1 0 0 1-1-1z',
 book:'M12 6Q8 3 2 4v15q6-1 10 2 4-3 10-2V4q-6-1-10 2v15',
 feather:'m3 21 12-12m-9 9v-6L15 3q6-3 6 4 0 2-4 5h-4l2 2-4 4Z',
 users:'M13 8a4 4 0 1 1-8 0 4 4 0 0 1 8 0M2 20v-1q0-4 4-4h6q4 0 4 4v1m0-16q6 3.5 0 7.5m3 4q3 1 3 4.5',
 picture:'M5 3h14q2 0 2 2v14q0 2-2 2H5q-2 0-2-2V5q0-2 2-2ZM3 17l5-5 4 4 4-5 5 6M11 8a1.5 1.5 0 1 0-3 0 1.5 1.5 0 0 0 3 0',
 down:'m6 9 6 6 6-6',right:'m9 6 6 6-6 6',arrow:'M4 12h16m-7-7 7 7-7 7',back:'M20 12H4m7-7-7 7 7 7',
 flag:'M6 3h12v18l-6-4-6 4z',
 file:'m14 2 5 5v13q0 2-2 2H6q-2 0-2-2V4q0-2 2-2h8v5h5M10 11l-2 3 2 3m3-6 2 3-2 3',
 copy:'M9 8h10q2 0 2 2v9q0 2-2 2H9q-2 0-2-2v-9q0-2 2-2ZM4 16H3V5q0-2 2-2h10v1',
 reset:'M3 10a9 9 0 1 1 1 7M3 4v6h6',replay:'M5 6a9 9 0 1 1-1 11M4 2v6h6m1 1 4 3-4 3z',
 full:'M3 9V4h5m8 0h5v5M3 15v5h5m8 0h5v-5',
 x:'M6 6l12 12M6 18 18 6',
 pointer:'m10 21-5-7q0-3 2-2l2 2V6q1-3 3 0v5-1q2-2 3 0v1q2-2 3 0v1q3-1 3 2l-1 6-2 1ZM5 3 4 2m0 5H2m8-4V1',
 bulb:'M8.5 16.5Q8 14.5 6 12a7.5 7.5 0 1 1 12 0q-2 2.5-2.5 4.5Zm1 3h5m-4 2.5h3',
 check:'m4 12 5 5L20 6'
}
const icon=id=>'<svg class="glyph" viewBox="0 0 24 24" aria-hidden="true"><path d="'+paths[id]+'"/></svg>'
