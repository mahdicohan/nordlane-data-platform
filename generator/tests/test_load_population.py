import pytest

from nordlane.load_population import parse

# Shortened from the SCB INSPIRE file: the id carries the grid square, the value is nested twice.
FEATURE = """\
<pd:StatisticalDistribution gml:id="Totalpopulation_lan01_SE_CRS3035RES1000mN{north}E{east}">
  <pd:areaOfDissemination><gml:Polygon/></pd:areaOfDissemination>
  <pd:value>
    <pd:StatisticalValue>
      <pd:value>{value}</pd:value>
    </pd:StatisticalValue>
  </pd:value>
</pd:StatisticalDistribution>
"""


def gml(*features: tuple[str, str, str]) -> str:
    return "".join(FEATURE.format(north=n, east=e, value=v) for n, e, v in features)


def test_parses_lower_left_corner_and_population():
    rows = parse(gml(("4015000", "4747000", "10.0"), ("4016000", "4747000", "3.0")))
    assert rows == [(4015000, 4747000, 10), (4016000, 4747000, 3)]


def test_feature_without_value_fails_instead_of_taking_the_next_value():
    # Without the count check, the regex would give the first square the second square's value.
    with pytest.raises(ValueError, match="parsed 1 of 2 features"):
        parse(gml(("4015000", "4747000", ""), ("4016000", "4747000", "3.0")))
