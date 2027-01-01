# frozen_string_literal: true

# The year story's background artwork: where the summits, hills and trail sit.
# Allure::YearReview::Scenery turns these control points into paths; nothing
# here depends on the reader's data. Landscapes are drawn in a box 600 high
# from x = -300 to 1500: a phone shows the middle (about 330 to 870), a wide
# desktop all of it.
module YearReviewScenesHelper
  SCENERY = Allure::YearReview::Scenery
  BASE = 640

  def year_review_distance_scene
    far = SCENERY.ridge([ [ -380, 300 ], [ -220, 352 ], [ -80, 340 ], [ 130, 262 ], [ 260, 312 ], [ 430, 232 ],
                          [ 560, 306 ], [ 700, 252 ], [ 830, 308 ], [ 990, 226 ], [ 1130, 300 ], [ 1280, 250 ],
                          [ 1430, 322 ], [ 1580, 268 ] ], seed: 11)
    mid = SCENERY.smooth([ [ -380, 340 ], [ -200, 372 ], [ -40, 330 ], [ 150, 318 ], [ 340, 356 ], [ 510, 314 ],
                           [ 700, 358 ], [ 900, 306 ], [ 1100, 360 ], [ 1300, 326 ], [ 1440, 366 ], [ 1580, 340 ] ])
    near = SCENERY.smooth([ [ -380, 452 ], [ -180, 410 ], [ 20, 440 ], [ 190, 400 ], [ 420, 448 ], [ 650, 408 ],
                            [ 860, 458 ], [ 1060, 414 ], [ 1280, 446 ], [ 1440, 418 ], [ 1580, 444 ] ])
    front = SCENERY.smooth([ [ -380, 520 ], [ -160, 556 ], [ 40, 532 ], [ 240, 505 ], [ 500, 566 ], [ 800, 522 ],
                             [ 1050, 562 ], [ 1280, 520 ], [ 1430, 552 ], [ 1580, 528 ] ])
    trail = SCENERY.smooth([ [ 540, 660 ], [ 600, 575 ], [ 710, 515 ], [ 640, 478 ], [ 505, 452 ], [ 520, 422 ],
                             [ 648, 398 ], [ 655, 370 ], [ 578, 350 ], [ 566, 328 ], [ 604, 320 ] ], samples: 14)

    {
      far: SCENERY.area(far, BASE),
      mid: SCENERY.area(mid, BASE),
      near: SCENERY.area(near, BASE),
      front: SCENERY.area(front, BASE),
      trail: SCENERY.ribbon(trail, from: 104, to: 4),
      trail_line: SCENERY.line(trail),
      mid_pines: year_review_pines(mid, [ [ 372, 26 ], [ 392, 36 ], [ 414, 24 ], [ 742, 30 ], [ 764, 42 ],
                                          [ 788, 28 ], [ 168, 30 ], [ 1000, 32 ], [ -150, 34 ], [ -124, 24 ],
                                          [ 1350, 36 ] ]),
      near_pines: year_review_pines(near, [ [ 352, 44 ], [ 380, 62 ], [ 408, 40 ], [ 806, 50 ], [ 836, 68 ],
                                            [ 868, 46 ], [ 140, 56 ], [ 1040, 60 ], [ -90, 58 ], [ -60, 42 ],
                                            [ -260, 50 ], [ 1240, 54 ], [ 1270, 70 ], [ 1480, 48 ] ]),
      front_pines: year_review_pines(front, [ [ 318, 92 ], [ 352, 128 ], [ 392, 78 ], [ 842, 84 ], [ 882, 120 ],
                                              [ 926, 72 ], [ 90, 100 ], [ 1110, 110 ], [ -220, 96 ], [ -184, 70 ],
                                              [ 1390, 104 ] ], sink: 12)
    }
  end

  def year_review_elevation_scene
    far = SCENERY.ridge([ [ -380, 420 ], [ -200, 330 ], [ -60, 394 ], [ 90, 330 ], [ 200, 370 ], [ 362, 268 ],
                          [ 480, 350 ], [ 560, 322 ], [ 772, 254 ], [ 880, 332 ], [ 1040, 278 ], [ 1230, 392 ],
                          [ 1400, 296 ], [ 1580, 390 ] ], seed: 23)
    massif = SCENERY.ridge([ [ -380, 500 ], [ -210, 416 ], [ -60, 512 ], [ 130, 428 ], [ 250, 478 ], [ 420, 322 ],
                             [ 500, 380 ], [ 618, 224 ], [ 724, 354 ], [ 792, 318 ], [ 936, 458 ], [ 1090, 372 ],
                             [ 1250, 490 ], [ 1400, 392 ], [ 1580, 480 ] ], seed: 5, roughness: 0.12)
    near = SCENERY.ridge([ [ -380, 500 ], [ -230, 548 ], [ -80, 556 ], [ 150, 486 ], [ 330, 540 ], [ 520, 478 ],
                           [ 700, 552 ], [ 905, 474 ], [ 1085, 540 ], [ 1280, 494 ], [ 1430, 546 ], [ 1580, 506 ] ],
      seed: 31, roughness: 0.09)
    # Each summit with the depth of its snow and of its shaded face.
    summits = { [ 618, 224 ] => [ 70, 160 ], [ 420, 322 ] => [ 40, 100 ], [ 792, 318 ] => [ 38, 92 ],
                [ 1090, 372 ] => [ 34, 84 ], [ -210, 416 ] => [ 32, 80 ], [ 1400, 392 ] => [ 32, 80 ] }

    {
      far: SCENERY.area(far, BASE),
      massif: SCENERY.area(massif, BASE),
      shades: summits.map { |summit, (_snow, depth)| SCENERY.shade(massif, summit, depth:, seed: summit.first.abs) },
      snows: summits.map { |summit, (snow, _depth)| SCENERY.snow_cap(massif, summit, depth: snow, seed: summit.first.abs) },
      snow_shades: summits.map { |summit, (snow, _depth)| SCENERY.shade(massif, summit, depth: snow * 0.62, seed: summit.first.abs) },
      near: SCENERY.area(near, BASE),
      near_pines: year_review_pines(near, [ [ 120, 52 ], [ 146, 76 ], [ 178, 46 ], [ 330, 40 ], [ 352, 58 ],
                                            [ 376, 36 ], [ 812, 48 ], [ 844, 70 ], [ 880, 54 ], [ 916, 80 ],
                                            [ 944, 44 ], [ 1120, 60 ], [ -250, 62 ], [ -222, 44 ], [ 1300, 70 ],
                                            [ 1330, 50 ] ], sink: 6),
      clouds: [ [ 372, 252, 150 ], [ 724, 204, 116 ], [ 96, 318, 130 ], [ 1150, 250, 160 ], [ -210, 330, 140 ] ]
        .map { |x, y, width| SCENERY.cloud(x, y, width) }
    }
  end

  # The brand's own landscape: contour lines over three rose hills, shared by
  # the data check, the opening and the recap.
  def year_review_brand_scene
    far = SCENERY.smooth([ [ -380, 430 ], [ -200, 466 ], [ -40, 420 ], [ 150, 418 ], [ 340, 458 ], [ 520, 402 ],
                           [ 720, 464 ], [ 900, 408 ], [ 1090, 448 ], [ 1280, 408 ], [ 1430, 462 ], [ 1580, 424 ] ])
    mid = SCENERY.smooth([ [ -380, 512 ], [ -160, 478 ], [ 20, 530 ], [ 220, 478 ], [ 440, 526 ], [ 660, 468 ],
                           [ 860, 530 ], [ 1080, 486 ], [ 1280, 522 ], [ 1430, 484 ], [ 1580, 520 ] ])
    near = SCENERY.smooth([ [ -380, 556 ], [ -140, 586 ], [ 60, 560 ], [ 260, 548 ], [ 480, 588 ], [ 760, 540 ],
                            [ 1020, 584 ], [ 1280, 552 ], [ 1430, 582 ], [ 1580, 558 ] ])
    route = SCENERY.smooth([ [ 250, 562 ], [ 370, 516 ], [ 450, 538 ], [ 560, 498 ], [ 660, 474 ], [ 726, 506 ],
                             [ 820, 488 ], [ 960, 452 ] ])
    contour = lambda do |cx, cy, radius, seed|
      SCENERY.contour(cx, cy, radius, seed:, wobble: 0.13, stretch: 1.25)
    end

    {
      contours: (1..9).map { |ring| contour.call(880, 190, 26 + (ring * 46), 40 + (ring / 4)) } +
        (1..5).map { |ring| contour.call(210, 470, 20 + (ring * 40), 61) },
      far: SCENERY.area(far, BASE),
      mid: SCENERY.area(mid, BASE),
      near: SCENERY.area(near, BASE),
      route: SCENERY.line(route),
      nodes: [ route.first, route[route.length / 2], route.last ]
    }
  end

  def year_review_contours(seed:)
    (1..10).map { |ring| SCENERY.contour(400, 400, 20 + (ring * 38), seed: seed + (ring / 3), wobble: 0.14, stretch: 1.15) }
  end

  def year_review_waves
    [ [ 484, 40, 210 ], [ 540, 36, 190 ] ].each_with_index.map do |(level, swell, period), index|
      controls = (-380..1580).step(period).each_with_index.map do |x, step|
        [ x + (index * 80), level + (step.even? ? swell / 2 : -swell / 2) ]
      end
      SCENERY.area(SCENERY.smooth([ [ -420, level ] ] + controls + [ [ 1620, level ] ]), BASE)
    end
  end

  # Where an outing's drawing starts and ends, read back from its own paths.
  def year_review_track_ends(track)
    first = track.paths.first.scan(/-?\d+(?:\.\d+)?/).first(2)
    last = track.paths.last.scan(/-?\d+(?:\.\d+)?/).last(2)

    [ first, last ]
  end

  private

  def year_review_pines(hill, trees, sink: 4)
    trees.map { |x, height| SCENERY.pine(x, SCENERY.height_at(hill, x) + sink, height) }.join(" ")
  end
end
