#!/usr/bin/env python3
"""Generate schedule.json for the Santa Tracker.

Outputs to nixos/modules/homelab/santa-tracker/schedule.json
"""

import json
import math
from datetime import datetime, timedelta, timezone
from pathlib import Path

OUT = Path(__file__).parent.parent / "nixos" / "modules" / "homelab" / "santa-tracker" / "schedule.json"


def utc(hour, minute=0):
    base = datetime(2026, 12, 24, 0, 0, tzinfo=timezone.utc)
    dt = base + timedelta(hours=hour, minutes=minute)
    return dt.isoformat().replace("+00:00", "Z")


def interpolate_pos(p1, p2, frac):
    return {
        "lat": p1["lat"] + (p2["lat"] - p1["lat"]) * frac,
        "lon": p1["lon"] + (p2["lon"] - p1["lon"]) * frac,
    }


REINDEER = [
    {"name": "Rudolph", "role": "Lead", "status": "Nose bright"},
    {"name": "Dasher", "role": "Speed", "status": "Top form"},
    {"name": "Dancer", "role": "Maneuvering", "status": "Graceful"},
    {"name": "Prancer", "role": "Climb", "status": "Steady"},
    {"name": "Vixen", "role": "Navigation", "status": "Locked on"},
    {"name": "Comet", "role": "Long haul", "status": "Strong"},
    {"name": "Cupid", "role": "Goodwill", "status": "Cheerful"},
    {"name": "Donner", "role": "Power", "status": "Warm"},
    {"name": "Blitzen", "role": "Weather", "status": "Sharp"},
]

DISPATCHES = [
    "Sleigh systems green. Antlers calibrated.",
    "Elves report gift loading ahead of schedule.",
    "Rudolph's nose reading: merry and bright.",
    "Clear skies over the Pacific.",
    "Hot cocoa service initialized in the sleigh.",
    "Toybag weight: optimal. Reindeer morale: high.",
    "North Pole comms: loud and clear.",
    "Cookie radar detecting fresh batches worldwide.",
    "Sleigh stealth mode: engaged over oceans.",
    "Elf Team Seven finished wrapping run early.",
    "Reindeer hoof-grip at 100% on approach.",
    "Gift tally crossing major milestone—nice work, everyone.",
]

# Each headline band represents the instant 20:00 local for its UTC offset.
# Every city listed must have that offset in its `timezone` field, except the
# held UTC-7/UTC-8 band at 04:00 UTC where UTC-7 reads 21:00 local and UTC-8
# reads 20:00 local.
HEADLINE_BANDS = [
    {
        "utc_h": 6,
        "offset": 14,
        "cities": [
            {"name": "Kiritimati", "country": "Kiribati", "lat": 1.87, "lon": -157.44, "pop": 8100, "timezone": "UTC+14", "fact": "Christmas Island sees sunrise before anywhere else on Earth."},
            {"name": "Lini", "country": "Kiribati", "lat": -11.53, "lon": 165.40, "pop": 2500, "timezone": "UTC+14", "fact": "Kiribati spans all four hemispheres."},
        ],
    },
    {
        "utc_h": 7,
        "offset": 13,
        "cities": [
            {"name": "Auckland", "country": "New Zealand", "lat": -36.85, "lon": 174.76, "pop": 1657000, "timezone": "UTC+13", "fact": "Auckland sits on an isthmus with two harbors."},
            {"name": "Suva", "country": "Fiji", "lat": -18.14, "lon": 178.44, "pop": 93900, "timezone": "UTC+13", "fact": "Fiji has more than 300 islands."},
            {"name": "Apia", "country": "Samoa", "lat": -13.83, "lon": -171.77, "pop": 37700, "timezone": "UTC+13", "fact": "Samoa skipped a whole day in 2011 to move across the dateline."},
            {"name": "Nuku'alofa", "country": "Tonga", "lat": -21.13, "lon": -175.20, "pop": 23200, "timezone": "UTC+13", "fact": "Tonga is one of the first countries to ring in New Year."},
        ],
    },
    {
        "utc_h": 8,
        "offset": 12,
        "cities": [
            {"name": "Majuro", "country": "Marshall Islands", "lat": 7.12, "lon": 171.18, "pop": 27700, "timezone": "UTC+12", "fact": "Majuro is a coral atoll barely above sea level."},
            {"name": "Petropavlovsk-Kamchatsky", "country": "Russia", "lat": 53.02, "lon": 158.65, "pop": 181000, "timezone": "UTC+12", "fact": "Surrounded by volcanoes and one of the world's most isolated cities."},
            {"name": "Anadyr", "country": "Russia", "lat": 64.73, "lon": 177.50, "pop": 15000, "timezone": "UTC+12", "fact": "The easternmost town in Russia."},
            {"name": "Fiji", "country": "Fiji", "lat": -17.71, "lon": 178.07, "pop": 1000000, "timezone": "UTC+12", "fact": "Fiji's waters hold some of the world's softest coral."},
        ],
    },
    {
        "utc_h": 9,
        "offset": 11,
        "cities": [
            {"name": "Noumea", "country": "New Caledonia", "lat": -22.27, "lon": 166.44, "pop": 94900, "timezone": "UTC+11", "fact": "New Caledonia has one of the world's largest lagoons."},
            {"name": "Magadan", "country": "Russia", "lat": 59.56, "lon": 150.80, "pop": 92000, "timezone": "UTC+11", "fact": "Known as the 'gateway to the Kolyma region'."},
            {"name": "Honiara", "country": "Solomon Islands", "lat": -9.43, "lon": 159.96, "pop": 84000, "timezone": "UTC+11", "fact": "The Solomon Islands has over 900 volcanic islands."},
            {"name": "Sydney", "country": "Australia", "lat": -33.87, "lon": 151.21, "pop": 5312000, "timezone": "UTC+11", "fact": "Sydney Harbour has the world's largest steel arch bridge."},
            {"name": "Melbourne", "country": "Australia", "lat": -37.81, "lon": 144.96, "pop": 4967000, "timezone": "UTC+11", "fact": "Melbourne was briefly the capital of Australia."},
        ],
    },
    {
        "utc_h": 10,
        "offset": 10,
        "cities": [
            {"name": "Brisbane", "country": "Australia", "lat": -27.47, "lon": 153.03, "pop": 2566000, "timezone": "UTC+10", "fact": "Brisbane is Australia's third-largest city."},
            {"name": "Vladivostok", "country": "Russia", "lat": 43.12, "lon": 131.87, "pop": 603000, "timezone": "UTC+10", "fact": "Russia's largest port on the Pacific."},
            {"name": "Port Moresby", "country": "Papua New Guinea", "lat": -9.47, "lon": 147.18, "pop": 364000, "timezone": "UTC+10", "fact": "Papua New Guinea has over 800 languages."},
            {"name": "Guam", "country": "USA", "lat": 13.44, "lon": 144.79, "pop": 169000, "timezone": "UTC+10", "fact": "Guam is the westernmost US territory."},
        ],
    },
    {
        "utc_h": 11,
        "offset": 9,
        "cities": [
            {"name": "Tokyo", "country": "Japan", "lat": 35.68, "lon": 139.76, "pop": 13960000, "timezone": "UTC+9", "fact": "Tokyo is the world's largest metropolitan area by population."},
            {"name": "Seoul", "country": "South Korea", "lat": 37.57, "lon": 126.98, "pop": 9720000, "timezone": "UTC+9", "fact": "Seoul has been the capital for more than 600 years."},
            {"name": "Pyongyang", "country": "North Korea", "lat": 39.03, "lon": 125.76, "pop": 2870000, "timezone": "UTC+9", "fact": "Pyongyang means 'flat land'."},
        ],
    },
    {
        "utc_h": 12,
        "offset": 8,
        "cities": [
            {"name": "Beijing", "country": "China", "lat": 39.90, "lon": 116.41, "pop": 21540000, "timezone": "UTC+8", "fact": "The Forbidden City has 9999 rooms according to legend."},
            {"name": "Singapore", "country": "Singapore", "lat": 1.35, "lon": 103.82, "pop": 5680000, "timezone": "UTC+8", "fact": "Singapore is one of three surviving city-states."},
            {"name": "Manila", "country": "Philippines", "lat": 14.60, "lon": 120.98, "pop": 18410000, "timezone": "UTC+8", "fact": "Manila is the most densely populated city proper in the world."},
            {"name": "Hong Kong", "country": "China", "lat": 22.32, "lon": 114.17, "pop": 7482000, "timezone": "UTC+8", "fact": "Hong Kong has more skyscrapers than any other city."},
            {"name": "Perth", "country": "Australia", "lat": -31.95, "lon": 115.86, "pop": 2059000, "timezone": "UTC+8", "fact": "Perth is closer to Jakarta than to Canberra."},
        ],
    },
    {
        "utc_h": 13,
        "offset": 7,
        "cities": [
            {"name": "Bangkok", "country": "Thailand", "lat": 13.75, "lon": 100.50, "pop": 10540000, "timezone": "UTC+7", "fact": "Bangkok's full ceremonial name is the longest city name in the world."},
            {"name": "Jakarta", "country": "Indonesia", "lat": -6.21, "lon": 106.85, "pop": 10560000, "timezone": "UTC+7", "fact": "Jakarta is sinking faster than any other big city."},
            {"name": "Hanoi", "country": "Vietnam", "lat": 21.03, "lon": 105.85, "pop": 8053000, "timezone": "UTC+7", "fact": "Hanoi's Old Quarter has streets named after the goods once sold on them."},
        ],
    },
    {
        "utc_h": 14,
        "offset": 6,
        "cities": [
            {"name": "Dhaka", "country": "Bangladesh", "lat": 23.81, "lon": 90.41, "pop": 21060000, "timezone": "UTC+6", "fact": "Dhaka is one of the most densely populated cities on Earth."},
            {"name": "Thimphu", "country": "Bhutan", "lat": 27.47, "lon": 89.64, "pop": 114000, "timezone": "UTC+6", "fact": "Bhutan measures Gross National Happiness."},
            {"name": "Almaty", "country": "Kazakhstan", "lat": 43.25, "lon": 76.91, "pop": 2200000, "timezone": "UTC+6", "fact": "Almaty means 'city of apples'."},
        ],
    },
    {
        "utc_h": 15,
        "offset": 5,
        "cities": [
            {"name": "Karachi", "country": "Pakistan", "lat": 24.86, "lon": 67.01, "pop": 14910000, "timezone": "UTC+5", "fact": "Karachi is one of the world's largest cities by population."},
            {"name": "Tashkent", "country": "Uzbekistan", "lat": 41.30, "lon": 69.28, "pop": 2572000, "timezone": "UTC+5", "fact": "Tashkent was rebuilt after a devastating 1966 earthquake."},
            {"name": "Malé", "country": "Maldives", "lat": 4.18, "lon": 73.51, "pop": 103000, "timezone": "UTC+5", "fact": "Malé is one of the smallest capitals by area."},
        ],
    },
    {
        "utc_h": 16,
        "offset": 4,
        "cities": [
            {"name": "Dubai", "country": "UAE", "lat": 25.20, "lon": 55.27, "pop": 3331000, "timezone": "UTC+4", "fact": "Dubai is home to the world's tallest building."},
            {"name": "Baku", "country": "Azerbaijan", "lat": 40.41, "lon": 49.87, "pop": 2300000, "timezone": "UTC+4", "fact": "Baku sits 28 meters below sea level."},
            {"name": "Muscat", "country": "Oman", "lat": 23.61, "lon": 58.54, "pop": 766000, "timezone": "UTC+4", "fact": "Muscat is one of the oldest cities in the Middle East."},
        ],
    },
    {
        "utc_h": 17,
        "offset": 3,
        "cities": [
            {"name": "Moscow", "country": "Russia", "lat": 55.76, "lon": 37.62, "pop": 12506000, "timezone": "UTC+3", "fact": "Moscow's metro stations are famous for chandeliers and mosaics."},
            {"name": "Istanbul", "country": "Turkey", "lat": 41.01, "lon": 28.98, "pop": 15460000, "timezone": "UTC+3", "fact": "Istanbul straddles two continents."},
            {"name": "Nairobi", "country": "Kenya", "lat": -1.29, "lon": 36.82, "pop": 4397000, "timezone": "UTC+3", "fact": "Nairobi has a national park right next to the city center."},
            {"name": "Riyadh", "country": "Saudi Arabia", "lat": 24.71, "lon": 46.68, "pop": 7508000, "timezone": "UTC+3", "fact": "Riyadh sits on an oasis in the desert."},
        ],
    },
    {
        "utc_h": 18,
        "offset": 2,
        "cities": [
            {"name": "Cairo", "country": "Egypt", "lat": 30.04, "lon": 31.24, "pop": 9842000, "timezone": "UTC+2", "fact": "Cairo is the largest city in Africa and the Arab world."},
            {"name": "Johannesburg", "country": "South Africa", "lat": -26.20, "lon": 28.05, "pop": 5640000, "timezone": "UTC+2", "fact": "Johannesburg was founded on the world's largest gold reef."},
            {"name": "Athens", "country": "Greece", "lat": 37.98, "lon": 23.73, "pop": 664000, "timezone": "UTC+2", "fact": "Athens has been inhabited for at least 5,000 years."},
            {"name": "Helsinki", "country": "Finland", "lat": 60.17, "lon": 24.94, "pop": 657000, "timezone": "UTC+2", "fact": "Helsinki is the world's second-northernmost capital."},
            {"name": "Jerusalem", "country": "Israel", "lat": 31.77, "lon": 35.21, "pop": 936000, "timezone": "UTC+2", "fact": "Jerusalem is one of the oldest continuously inhabited cities."},
        ],
    },
    {
        "utc_h": 19,
        "offset": 1,
        "cities": [
            {"name": "Berlin", "country": "Germany", "lat": 52.52, "lon": 13.41, "pop": 3645000, "timezone": "UTC+1", "fact": "Berlin has more bridges than Venice."},
            {"name": "Paris", "country": "France", "lat": 48.86, "lon": 2.35, "pop": 2161000, "timezone": "UTC+1", "fact": "The Eiffel Tower can grow 15 cm taller in summer."},
            {"name": "Lagos", "country": "Nigeria", "lat": 6.52, "lon": 3.38, "pop": 14860000, "timezone": "UTC+1", "fact": "Lagos is Africa's largest city by population."},
            {"name": "Warsaw", "country": "Poland", "lat": 52.23, "lon": 21.01, "pop": 1790000, "timezone": "UTC+1", "fact": "Warsaw's Old Town was rebuilt from rubble after WWII."},
            {"name": "Vienna", "country": "Austria", "lat": 48.21, "lon": 16.37, "pop": 1921000, "timezone": "UTC+1", "fact": "Vienna has the world's oldest zoo, founded in 1752."},
        ],
    },
    {
        "utc_h": 20,
        "offset": 0,
        "cities": [
            {"name": "London", "country": "UK", "lat": 51.51, "lon": -0.13, "pop": 8799000, "timezone": "UTC+0", "fact": "Big Ben is actually the name of the bell, not the tower."},
            {"name": "Dublin", "country": "Ireland", "lat": 53.35, "lon": -6.26, "pop": 553000, "timezone": "UTC+0", "fact": "Dublin was founded by Vikings."},
            {"name": "Accra", "country": "Ghana", "lat": 5.60, "lon": -0.19, "pop": 2388000, "timezone": "UTC+0", "fact": "Accra was the first capital of a sub-Saharan African colony."},
            {"name": "Reykjavik", "country": "Iceland", "lat": 64.15, "lon": -21.94, "pop": 131000, "timezone": "UTC+0", "fact": "Reykjavik is the world's northernmost capital."},
        ],
    },
    {
        "utc_h": 21,
        "offset": -1,
        "cities": [
            {"name": "Praia", "country": "Cape Verde", "lat": 14.93, "lon": -23.51, "pop": 159000, "timezone": "UTC-1", "fact": "Cape Verde was an important stop for transatlantic ships."},
            {"name": "Ponta Delgada", "country": "Azores, Portugal", "lat": 37.74, "lon": -25.67, "pop": 68000, "timezone": "UTC-1", "fact": "The Azores are the tips of underwater volcanoes."},
        ],
    },
    {
        "utc_h": 22,
        "offset": -2,
        "cities": [
            {"name": "South Georgia", "country": "South Georgia", "lat": -54.43, "lon": -36.59, "pop": 30, "timezone": "UTC-2", "fact": "South Georgia has more penguins than people."},
        ],
    },
    {
        "utc_h": 23,
        "offset": -3,
        "cities": [
            {"name": "Buenos Aires", "country": "Argentina", "lat": -34.60, "lon": -58.38, "pop": 2891000, "timezone": "UTC-3", "fact": "Buenos Aires has the world's widest avenue."},
            {"name": "Rio de Janeiro", "country": "Brazil", "lat": -22.91, "lon": -43.17, "pop": 6748000, "timezone": "UTC-3", "fact": "Rio's Christ the Redeemer is one of the New Seven Wonders."},
            {"name": "Santiago", "country": "Chile", "lat": -33.45, "lon": -70.67, "pop": 7119000, "timezone": "UTC-3", "fact": "Santiago sits in a valley between the Andes and coastal ranges."},
        ],
    },
    {
        "utc_h": 24,
        "offset": -4,
        "cities": [
            {"name": "Halifax", "country": "Canada", "lat": 44.65, "lon": -63.57, "pop": 431000, "timezone": "UTC-4", "fact": "Halifax sent the first rescue ships to the Titanic."},
            {"name": "Caracas", "country": "Venezuela", "lat": 10.48, "lon": -66.90, "pop": 1943000, "timezone": "UTC-4", "fact": "Caracas sits in a valley 900 meters above sea level."},
            {"name": "La Paz", "country": "Bolivia", "lat": -16.50, "lon": -68.12, "pop": 877000, "timezone": "UTC-4", "fact": "La Paz is the world's highest administrative capital."},
            {"name": "Manaus", "country": "Brazil", "lat": -3.12, "lon": -60.02, "pop": 2219000, "timezone": "UTC-4", "fact": "Manaus sits where the Amazon and Negro rivers meet."},
        ],
    },
    {
        "utc_h": 25,
        "offset": -5,
        "cities": [
            {"name": "New York", "country": "USA", "lat": 40.71, "lon": -74.01, "pop": 8468000, "timezone": "UTC-5", "fact": "New York was the first capital of the United States."},
            {"name": "Toronto", "country": "Canada", "lat": 43.65, "lon": -79.38, "pop": 2731000, "timezone": "UTC-5", "fact": "Toronto has the world's longest street, Yonge Street."},
            {"name": "Miami", "country": "USA", "lat": 25.76, "lon": -80.19, "pop": 441000, "timezone": "UTC-5", "fact": "Miami is the only major US city founded by a woman."},
            {"name": "Bogotá", "country": "Colombia", "lat": 4.71, "lon": -74.07, "pop": 7181000, "timezone": "UTC-5", "fact": "Bogotá is one of the highest capital cities."},
            {"name": "Lima", "country": "Peru", "lat": -12.05, "lon": -77.04, "pop": 9675000, "timezone": "UTC-5", "fact": "Lima is the second-driest capital after Cairo."},
        ],
    },
    {
        "utc_h": 26,
        "offset": -6,
        "cities": [
            {"name": "Chicago", "country": "USA", "lat": 41.88, "lon": -87.63, "pop": 2716000, "timezone": "UTC-6", "fact": "Chicago's river is dyed green on St. Patrick's Day."},
            {"name": "Mexico City", "country": "Mexico", "lat": 19.43, "lon": -99.13, "pop": 9200000, "timezone": "UTC-6", "fact": "Mexico City was built on a drained lake."},
            {"name": "Guatemala City", "country": "Guatemala", "lat": 14.63, "lon": -90.51, "pop": 2458000, "timezone": "UTC-6", "fact": "Guatemala City sits in a valley surrounded by volcanoes."},
            {"name": "San José", "country": "Costa Rica", "lat": 9.93, "lon": -84.09, "pop": 1379000, "timezone": "UTC-6", "fact": "Costa Rica has no army."},
            {"name": "Saskatoon", "country": "Canada", "lat": 52.13, "lon": -106.67, "pop": 266000, "timezone": "UTC-6", "fact": "Saskatoon is known as the 'City of Bridges'."},
        ],
    },
    {
        # The UTC-7 band is held to 04:00 UTC so Utah sees Santa at 21:00 MT.
        # UTC-8 cities in the same band still read 20:00 PT at 04:00 UTC.
        # The headline city list is attached to the final approach waypoint.
        "utc_h": 28,
        "offset": -7,
        "cities": [
            {"name": "Salt Lake City", "country": "USA", "lat": 40.7608, "lon": -111.8910, "pop": 199000, "timezone": "UTC-7", "fact": "Salt Lake City hosted the 2002 Winter Olympics."},
            {"name": "Denver", "country": "USA", "lat": 39.74, "lon": -104.99, "pop": 711000, "timezone": "UTC-7", "fact": "Denver is exactly one mile above sea level."},
            {"name": "Phoenix", "country": "USA", "lat": 33.45, "lon": -112.07, "pop": 1690000, "timezone": "UTC-7", "fact": "Phoenix is the hottest major city in the US."},
            {"name": "Los Angeles", "country": "USA", "lat": 34.05, "lon": -118.24, "pop": 3899000, "timezone": "UTC-8", "fact": "Los Angeles is home to the world's largest movie industry."},
            {"name": "Seattle", "country": "USA", "lat": 47.61, "lon": -122.33, "pop": 737000, "timezone": "UTC-8", "fact": "Seattle is the birthplace of Starbucks."},
            {"name": "San Francisco", "country": "USA", "lat": 37.77, "lon": -122.42, "pop": 875000, "timezone": "UTC-8", "fact": "The Golden Gate Bridge was once the longest suspension bridge."},
            {"name": "Vancouver", "country": "Canada", "lat": 49.28, "lon": -123.12, "pop": 662000, "timezone": "UTC-8", "fact": "Vancouver is regularly ranked among the world's most livable cities."},
        ],
    },
    {
        "utc_h": 29,
        "offset": -8,
        "cities": [
            {"name": "Anchorage", "country": "USA", "lat": 61.22, "lon": -149.90, "pop": 288000, "timezone": "UTC-9", "fact": "Anchorage is closer to Russia than to the US capital."},
            {"name": "Juneau", "country": "USA", "lat": 58.30, "lon": -134.42, "pop": 32000, "timezone": "UTC-9", "fact": "Juneau has no road connecting it to the rest of Alaska."},
        ],
    },
    {
        "utc_h": 30,
        "offset": -9,
        "cities": [
            {"name": "Honolulu", "country": "USA", "lat": 21.31, "lon": -157.86, "pop": 350000, "timezone": "UTC-10", "fact": "Honolulu is the most remote major city on Earth."},
            {"name": "Papeete", "country": "Tahiti", "lat": -17.53, "lon": -149.56, "pop": 136000, "timezone": "UTC-10", "fact": "Tahiti is the largest island in French Polynesia."},
        ],
    },
    {
        "utc_h": 31,
        "offset": -10,
        "cities": [
            {"name": "Pago Pago", "country": "American Samoa", "lat": -14.28, "lon": -170.70, "pop": 11000, "timezone": "UTC-11", "fact": "American Samoa is the last US territory to see the new year."},
            {"name": "Midway Atoll", "country": "USA", "lat": 28.21, "lon": -177.37, "pop": 40, "timezone": "UTC-11", "fact": "Midway was the turning point of the Pacific War."},
        ],
    },
]

# Explicit approach waypoints for the 02:00-04:00 UTC window. These keep Santa
# outside the 300 km Utah radius until the 04:00 UTC arrival.
UTAH_APPROACH = [
    {"utc_h": 26, "utc_m": 15, "lat": 20.0, "lon": -98.0, "tagline": "Santa crosses the Gulf of Mexico on the way north."},
    {"utc_h": 26, "utc_m": 30, "lat": 25.0, "lon": -105.0, "tagline": "Clear skies over the Sierra Madre."},
    {"utc_h": 26, "utc_m": 45, "lat": 30.0, "lon": -112.0, "tagline": "Reindeer pick up speed for the mountain approach."},
    {"utc_h": 27, "utc_m": 0, "lat": 35.0, "lon": -120.0, "tagline": "Santa banks west of the Rockies for the final US run."},
    {"utc_h": 27, "utc_m": 15, "lat": 36.0, "lon": -119.0, "tagline": "Descending through clear skies over the Mojave."},
    {"utc_h": 27, "utc_m": 30, "lat": 37.0, "lon": -118.0, "tagline": "Rudolph locks onto Salt Lake beacon."},
    {"utc_h": 27, "utc_m": 45, "lat": 38.0, "lon": -117.0, "tagline": "Reindeer hoof-grip at 100% on approach."},
    {"utc_h": 28, "utc_m": 0, "lat": 40.7608, "lon": -111.8910, "tagline": "Santa is overhead in Salt Lake City!"},
]


def headline_position(band):
    c = band["cities"][0]
    return {"lat": c["lat"], "lon": c["lon"]}


def build_schedule():
    stops = []
    prev_band = None
    prev_pos = None
    dispatch_idx = 0

    for band in HEADLINE_BANDS:
        if prev_band is None:
            pos = headline_position(band)
            stops.append(make_stop(band["utc_h"], 0, pos, band["cities"], True, dispatch_idx % len(DISPATCHES)))
            dispatch_idx += 1
            prev_band = band
            prev_pos = pos
            continue

        leg_hours = band["utc_h"] - prev_band["utc_h"]
        leg_minutes = leg_hours * 60

        # Special case: the UTC-7 approach leg replaces the default interpolation
        # from the UTC-6 band (Guatemala area) to the UTC-7/UTC-8 band (SLC).
        if band["utc_h"] == 28:
            for wp in UTAH_APPROACH[:-1]:
                stops.append(
                    make_stop(
                        wp["utc_h"],
                        wp["utc_m"],
                        {"lat": wp["lat"], "lon": wp["lon"]},
                        [],
                        False,
                        dispatch_idx % len(DISPATCHES),
                        tagline=wp["tagline"],
                    )
                )
                dispatch_idx += 1
            # The final waypoint at 04:00 UTC is the headline arrival.
            final = UTAH_APPROACH[-1]
            stops.append(
                make_stop(
                    final["utc_h"],
                    final["utc_m"],
                    {"lat": final["lat"], "lon": final["lon"]},
                    band["cities"],
                    True,
                    dispatch_idx % len(DISPATCHES),
                    tagline=final["tagline"],
                )
            )
            dispatch_idx += 1
            prev_band = band
            prev_pos = {"lat": final["lat"], "lon": final["lon"]}
            continue

        filler_count = max(1, leg_minutes // 8)
        for i in range(1, filler_count + 1):
            frac = i / (filler_count + 1)
            minutes = round(leg_minutes * frac)
            if minutes >= leg_minutes:
                continue
            pos = interpolate_pos(prev_pos, headline_position(band), frac)
            stops.append(
                make_stop(
                    prev_band["utc_h"],
                    minutes,
                    pos,
                    [],
                    False,
                    dispatch_idx % len(DISPATCHES),
                )
            )
            dispatch_idx += 1

        pos = headline_position(band)
        stops.append(make_stop(band["utc_h"], 0, pos, band["cities"], True, dispatch_idx % len(DISPATCHES)))
        dispatch_idx += 1
        prev_band = band
        prev_pos = pos

    stops.sort(key=lambda s: s["utc"])
    return stops


def make_stop(hour, minute, pos, cities, headline, dispatch_idx, tagline=None):
    dt = datetime(2026, 12, 24, 0, 0, tzinfo=timezone.utc) + timedelta(hours=hour, minutes=minute)
    ts = dt.isoformat().replace("+00:00", "Z")

    elapsed_minutes = hour * 60 + minute
    total_minutes = 25 * 60
    gifts = int(1_000_000 + (3_000_000_000 - 1_000_000) * (elapsed_minutes / total_minutes))

    return {
        "utc": ts,
        "position": pos,
        "cities": cities,
        "headline": headline,
        "tagline": tagline if tagline is not None else DISPATCHES[dispatch_idx % len(DISPATCHES)],
        "reindeer": REINDEER,
        "stats": {
            "giftsDelivered": gifts,
            "sleighSpeed": "Mach 12",
            "altitude": f"{35 + elapsed_minutes % 20} km",
            "temperature": f"{-45 + (elapsed_minutes % 10)}°C",
        },
    }


if __name__ == "__main__":
    schedule = build_schedule()
    OUT.parent.mkdir(parents=True, exist_ok=True)
    with OUT.open("w") as f:
        json.dump(schedule, f, indent=2)
    print(f"Wrote {len(schedule)} stops to {OUT}")
