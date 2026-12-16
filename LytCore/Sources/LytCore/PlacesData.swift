import Foundation

// Built-in place names for the map style, picked by hand: big cities everywhere, cities and regions that come up
// in Hindi, Punjabi and Urdu songs (with the spellings lyrics use), and streets and districts songs name.
// Coordinates are approximate, to about a city block. A bigger list (GeoNames) can be merged in later.

public enum Places {
    /// Our own places for sections that name none: a street or a crossing in a city, chosen by us.
    public static let ours: [Place] = [
        Place("Shibuya Crossing", "Tokyo, Japan", 35.6595, 139.7005, .spot),
        Place("Marine Drive", "Mumbai, India", 18.9430, 72.8230, .spot),
        Place("Brooklyn Bridge", "New York, USA", 40.7036, -73.9944, .spot),
        Place("Piccadilly Circus", "London, UK", 51.5101, -0.1340, .spot),
        Place("Pont des Arts", "Paris, France", 48.8583, 2.3375, .spot),
        Place("Copacabana", "Rio de Janeiro, Brazil", -22.9711, -43.1822, .district),
        Place("Nyhavn", "Copenhagen, Denmark", 55.6797, 12.5907, .spot),
        Place("Hollywood Boulevard", "Los Angeles, USA", 34.1016, -118.3267, .spot),
        Place("Connaught Place", "New Delhi, India", 28.6315, 77.2167, .spot),
        Place("Lake Shore Drive", "Chicago, USA", 41.8925, -87.6145, .spot),
        Place("Gangnam", "Seoul, South Korea", 37.4979, 127.0276, .district),
        Place("Bondi Beach", "Sydney, Australia", -33.8908, 151.2743, .district),
        Place("Dubai Marina", "Dubai, UAE", 25.0805, 55.1403, .district),
        Place("Golden Temple", "Amritsar, India", 31.6200, 74.8765, .spot),
    ]

    static func make() -> Gazetteer {
        var g = Gazetteer()
        func c(_ name: String, _ area: String, _ lat: Double, _ lon: Double, _ also: [String] = [], _ scale: Place.Scale = .city) {
            g.add(Place(name, area, lat, lon, scale), also: also)
        }
        // South Asia, with the spellings songs use
        c("Delhi", "Delhi, India", 28.6139, 77.2090, ["Dilli", "Dehli", "New Delhi", "Nayi Dilli"])
        c("Mumbai", "Maharashtra, India", 19.0760, 72.8777, ["Bombay", "Bambai", "Mumbai Nagri"])
        c("Kolkata", "West Bengal, India", 22.5726, 88.3639, ["Calcutta", "Kolkatta"])
        c("Chennai", "Tamil Nadu, India", 13.0827, 80.2707, ["Madras"])
        c("Bengaluru", "Karnataka, India", 12.9716, 77.5946, ["Bangalore"])
        c("Hyderabad", "Telangana, India", 17.3850, 78.4867)
        c("Pune", "Maharashtra, India", 18.5204, 73.8567, ["Poona"])
        c("Jaipur", "Rajasthan, India", 26.9124, 75.7873, ["Pink City"])
        c("Udaipur", "Rajasthan, India", 24.5854, 73.7125)
        c("Jaisalmer", "Rajasthan, India", 26.9157, 70.9083)
        c("Agra", "Uttar Pradesh, India", 27.1767, 78.0081)
        c("Lucknow", "Uttar Pradesh, India", 26.8467, 80.9462, ["Lakhnau"])
        c("Varanasi", "Uttar Pradesh, India", 25.3176, 82.9739, ["Banaras", "Benares", "Kashi"])
        c("Amritsar", "Punjab, India", 31.6340, 74.8723, ["Ambarsar"])
        c("Ludhiana", "Punjab, India", 30.9010, 75.8573)
        c("Jalandhar", "Punjab, India", 31.3260, 75.5762, ["Jallandhar"])
        c("Patiala", "Punjab, India", 30.3398, 76.3869)
        c("Chandigarh", "India", 30.7333, 76.7794)
        c("Mohali", "Punjab, India", 30.7046, 76.7179)
        c("Punjab", "India and Pakistan", 30.9000, 75.8500, ["Panjab"], .region)
        c("Shimla", "Himachal Pradesh, India", 31.1048, 77.1734, ["Simla"])
        c("Manali", "Himachal Pradesh, India", 32.2432, 77.1892)
        c("Kashmir", "India and Pakistan", 34.0837, 74.7973, ["Kashmeer", "Srinagar"], .region)
        c("Ladakh", "India", 34.1526, 77.5771, ["Leh"], .region)
        c("Goa", "India", 15.4909, 73.8278, [], .region)
        c("Kerala", "India", 10.8505, 76.2711, [], .region)
        c("Rajasthan", "India", 27.0238, 74.2179, [], .region)
        c("Bihar", "India", 25.0961, 85.3131, [], .region)
        c("Patna", "Bihar, India", 25.5941, 85.1376)
        c("Ahmedabad", "Gujarat, India", 23.0225, 72.5714, ["Amdavad"])
        c("Surat", "Gujarat, India", 21.1702, 72.8311)
        c("Indore", "Madhya Pradesh, India", 22.7196, 75.8577)
        c("Bhopal", "Madhya Pradesh, India", 23.2599, 77.4126)
        c("Rishikesh", "Uttarakhand, India", 30.0869, 78.2676)
        c("Haridwar", "Uttarakhand, India", 29.9457, 78.1642)
        c("Darjeeling", "West Bengal, India", 27.0410, 88.2663)
        c("Lahore", "Punjab, Pakistan", 31.5204, 74.3587, ["Lahor"])
        c("Karachi", "Sindh, Pakistan", 24.8607, 67.0011)
        c("Islamabad", "Pakistan", 33.6844, 73.0479)
        c("Peshawar", "Pakistan", 34.0151, 71.5249)
        c("Dhaka", "Bangladesh", 23.8103, 90.4125, ["Dacca"])
        c("Kathmandu", "Nepal", 27.7172, 85.3240)
        c("Colombo", "Sri Lanka", 6.9271, 79.8612)
        // Middle East and Africa
        c("Dubai", "UAE", 25.2048, 55.2708)
        c("Abu Dhabi", "UAE", 24.4539, 54.3773)
        c("Doha", "Qatar", 25.2854, 51.5310)
        c("Istanbul", "Turkey", 41.0082, 28.9784, ["Constantinople"])
        c("Cairo", "Egypt", 30.0444, 31.2357)
        c("Lagos", "Nigeria", 6.5244, 3.3792)
        c("Accra", "Ghana", 5.6037, -0.1870)
        c("Nairobi", "Kenya", -1.2921, 36.8219)
        c("Johannesburg", "South Africa", -26.2041, 28.0473, ["Joburg", "Jozi"])
        c("Cape Town", "South Africa", -33.9249, 18.4241)
        c("Marrakech", "Morocco", 31.6295, -7.9811, ["Marrakesh"])
        c("Casablanca", "Morocco", 33.5731, -7.5898)
        // Europe
        c("London", "UK", 51.5074, -0.1278)
        c("Manchester", "UK", 53.4808, -2.2426)
        c("Liverpool", "UK", 53.4084, -2.9916)
        c("Birmingham", "UK", 52.4862, -1.8904)
        c("Glasgow", "UK", 55.8642, -4.2518)
        c("Edinburgh", "UK", 55.9533, -3.1883)
        c("Dublin", "Ireland", 53.3498, -6.2603)
        c("Paris", "France", 48.8566, 2.3522)
        c("Marseille", "France", 43.2965, 5.3698)
        c("Berlin", "Germany", 52.5200, 13.4050)
        c("Munich", "Germany", 48.1351, 11.5820, ["München"])
        c("Hamburg", "Germany", 53.5511, 9.9937)
        c("Amsterdam", "Netherlands", 52.3676, 4.9041)
        c("Brussels", "Belgium", 50.8503, 4.3517)
        c("Copenhagen", "Denmark", 55.6761, 12.5683)
        c("Stockholm", "Sweden", 59.3293, 18.0686)
        c("Oslo", "Norway", 59.9139, 10.7522)
        c("Helsinki", "Finland", 60.1699, 24.9384)
        c("Reykjavik", "Iceland", 64.1466, -21.9426, ["Reykjavík"])
        c("Madrid", "Spain", 40.4168, -3.7038)
        c("Barcelona", "Spain", 41.3874, 2.1686)
        c("Ibiza", "Spain", 38.9067, 1.4206)
        c("Lisbon", "Portugal", 38.7223, -9.1393, ["Lisboa"])
        c("Rome", "Italy", 41.9028, 12.4964, ["Roma"])
        c("Milan", "Italy", 45.4642, 9.1900, ["Milano"])
        c("Venice", "Italy", 45.4408, 12.3155, ["Venezia"])
        c("Naples", "Italy", 40.8518, 14.2681, ["Napoli"])
        c("Vienna", "Austria", 48.2082, 16.3738, ["Wien"])
        c("Prague", "Czechia", 50.0755, 14.4378)
        c("Budapest", "Hungary", 47.4979, 19.0402)
        c("Warsaw", "Poland", 52.2297, 21.0122)
        c("Athens", "Greece", 37.9838, 23.7275)
        c("Moscow", "Russia", 55.7558, 37.6173)
        c("Kyiv", "Ukraine", 50.4501, 30.5234, ["Kiev"])
        // Americas
        c("New York", "USA", 40.7128, -74.0060, ["New York City", "NYC", "the Big Apple"])
        c("Brooklyn", "New York, USA", 40.6782, -73.9442, [], .district)
        c("Harlem", "New York, USA", 40.8116, -73.9465, [], .district)
        c("the Bronx", "New York, USA", 40.8448, -73.8648, ["Bronx"], .district)
        c("Queens", "New York, USA", 40.7282, -73.7949, [], .district)
        c("Manhattan", "New York, USA", 40.7831, -73.9712, [], .district)
        c("Times Square", "New York, USA", 40.7580, -73.9855, [], .spot)
        c("Broadway", "New York, USA", 40.7590, -73.9845, [], .spot)
        c("Los Angeles", "California, USA", 34.0522, -118.2437, ["LA", "L.A.", "City of Angels"])
        c("Hollywood", "Los Angeles, USA", 34.0928, -118.3287, [], .district)
        c("Compton", "Los Angeles, USA", 33.8958, -118.2201, [], .district)
        c("Malibu", "California, USA", 34.0259, -118.7798)
        c("Sunset Boulevard", "Los Angeles, USA", 34.0900, -118.3617, ["Sunset Blvd"], .spot)
        c("San Francisco", "California, USA", 37.7749, -122.4194, ["Frisco", "the Bay Area"])
        c("Oakland", "California, USA", 37.8044, -122.2712)
        c("Las Vegas", "Nevada, USA", 36.1699, -115.1398, ["Vegas", "Sin City"])
        c("Chicago", "Illinois, USA", 41.8781, -87.6298, ["Chi-town", "Chiraq"])
        c("Detroit", "Michigan, USA", 42.3314, -83.0458)
        c("Atlanta", "Georgia, USA", 33.7490, -84.3880, ["ATL", "the A"])
        c("Miami", "Florida, USA", 25.7617, -80.1918)
        c("New Orleans", "Louisiana, USA", 29.9511, -90.0715, ["NOLA"])
        c("Nashville", "Tennessee, USA", 36.1627, -86.7816)
        c("Memphis", "Tennessee, USA", 35.1495, -90.0490)
        c("Houston", "Texas, USA", 29.7604, -95.3698, ["H-Town"])
        c("Dallas", "Texas, USA", 32.7767, -96.7970)
        c("Austin", "Texas, USA", 30.2672, -97.7431)
        c("Seattle", "Washington, USA", 47.6062, -122.3321)
        c("Portland", "Oregon, USA", 45.5152, -122.6784)
        c("Boston", "Massachusetts, USA", 42.3601, -71.0589)
        c("Philadelphia", "Pennsylvania, USA", 39.9526, -75.1652, ["Philly"])
        c("Washington", "D.C., USA", 38.9072, -77.0369, ["D.C.", "DC"])
        c("Baltimore", "Maryland, USA", 39.2904, -76.6122)
        c("California", "USA", 36.7783, -119.4179, ["Cali"], .region)
        c("Texas", "USA", 31.9686, -99.9018, [], .region)
        c("Georgia", "USA", 32.1656, -82.9001, [], .region)
        c("Toronto", "Canada", 43.6532, -79.3832, ["the 6ix", "the Six"])
        c("Montreal", "Canada", 45.5019, -73.5674, ["Montréal"])
        c("Vancouver", "Canada", 49.2827, -123.1207)
        c("Brampton", "Ontario, Canada", 43.7315, -79.7624)
        c("Surrey", "British Columbia, Canada", 49.1913, -122.8490)
        c("Mexico City", "Mexico", 19.4326, -99.1332, ["CDMX"])
        c("Havana", "Cuba", 23.1136, -82.3666, ["La Habana"])
        c("Kingston", "Jamaica", 17.9712, -76.7936)
        c("San Juan", "Puerto Rico", 18.4655, -66.1057)
        c("Medellín", "Colombia", 6.2442, -75.5812, ["Medellin"])
        c("Bogotá", "Colombia", 4.7110, -74.0721, ["Bogota"])
        c("Rio de Janeiro", "Brazil", -22.9068, -43.1729, ["Rio"])
        c("São Paulo", "Brazil", -23.5505, -46.6333, ["Sao Paulo"])
        c("Buenos Aires", "Argentina", -34.6037, -58.3816)
        c("Santiago", "Chile", -33.4489, -70.6693)
        c("Lima", "Peru", -12.0464, -77.0428)
        // East Asia and Oceania
        c("Tokyo", "Japan", 35.6812, 139.7671)
        c("Shibuya", "Tokyo, Japan", 35.6580, 139.7016, [], .district)
        c("Shinjuku", "Tokyo, Japan", 35.6938, 139.7034, [], .district)
        c("Osaka", "Japan", 34.6937, 135.5023)
        c("Kyoto", "Japan", 35.0116, 135.7681)
        c("Seoul", "South Korea", 37.5665, 126.9780)
        c("Gangnam", "Seoul, South Korea", 37.4979, 127.0276, [], .district)
        c("Beijing", "China", 39.9042, 116.4074, ["Peking"])
        c("Shanghai", "China", 31.2304, 121.4737)
        c("Hong Kong", "China", 22.3193, 114.1694)
        c("Taipei", "Taiwan", 25.0330, 121.5654)
        c("Bangkok", "Thailand", 13.7563, 100.5018)
        c("Singapore", "Singapore", 1.3521, 103.8198)
        c("Bali", "Indonesia", -8.3405, 115.0920, [], .region)
        c("Manila", "Philippines", 14.5995, 120.9842)
        c("Sydney", "Australia", -33.8688, 151.2093)
        c("Melbourne", "Australia", -37.8136, 144.9631)
        c("Auckland", "New Zealand", -36.8485, 174.7633)
        return g
    }
}

extension Gazetteer {
    /// The hand-picked list that ships with the app.
    public static let builtIn: Gazetteer = Places.make()
}
