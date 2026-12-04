defmodule Gorgon.Learning.LeastSquaresTest do
  use ExUnit.Case, async: true

  alias Gorgon.Learning.LeastSquares

  test "recovers exact linear parameters" do
    # y = 3 + 2a - 1.5b
    rows =
      for a <- 0..4, b <- 0..3 do
        {%{0 => 1.0, 1 => a * 1.0, 2 => b * 1.0}, 3 + 2 * a - 1.5 * b, :exact}
      end

    %{beta: {c, wa, wb}} = LeastSquares.fit(rows, 3)
    assert_in_delta c, 3.0, 1.0e-4
    assert_in_delta wa, 2.0, 1.0e-4
    assert_in_delta wb, -1.5, 1.0e-4
  end

  test "a reading at the floor only bounds the fit from above" do
    # y = c + x with exact readings at x = 1..3 (c = 10); a floor reading
    # at x = -20 says c - 20 <= 0, which already holds, so it changes nothing.
    rows =
      for(x <- 1..3, do: {%{0 => 1.0, 1 => x * 1.0}, 10.0 + x, :exact}) ++
        [{%{0 => 1.0, 1 => -20.0}, 0.0, :at_most}]

    %{beta: {c, w}} = LeastSquares.fit(rows, 2)
    assert_in_delta c, 10.0, 1.0e-4
    assert_in_delta w, 1.0, 1.0e-4
  end

  test "a parameter seen only through floor readings ends at its limit" do
    # Parameter 1 only appears in rows reading 0 with offsets 5 and 8:
    # p + 5 <= 0 and p + 8 <= 0, so the largest consistent p is -8.
    rows = [
      {%{0 => 1.0}, 4.0, :exact},
      {%{1 => 1.0, 2 => 5.0}, 0.0, :at_most},
      {%{1 => 1.0, 2 => 8.0}, 0.0, :at_most},
      {%{2 => 1.0}, 1.0, :exact}
    ]

    %{beta: beta} = LeastSquares.fit(rows, 3)
    assert_in_delta elem(beta, 2), 1.0, 1.0e-3
    assert elem(beta, 1) + 8 * elem(beta, 2) <= 1.0e-3
  end
end
