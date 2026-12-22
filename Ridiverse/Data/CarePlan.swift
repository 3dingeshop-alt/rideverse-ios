import Foundation

/// Wie gründlich ein Fahrzeug gepflegt werden soll. „Gründlich“ ist die bisherige Liste und bleibt der Standard.
enum CareLevel: String, Codable, CaseIterable, Identifiable {
    case basic, standard, full
    var id: String { rawValue }

    var title: String {
        switch self {
        case .basic: return featureText("Nur Sicherheit", "Safety only")
        case .standard: return featureText("Gründlich", "Thorough")
        case .full: return featureText("Schrauber", "Mechanic")
        }
    }

    var detail: String {
        switch self {
        case .basic: return featureText("Das Wichtigste, schnell erledigt", "The essentials, quickly done")
        case .standard: return featureText("Alle regelmäßigen Punkte", "All regular items")
        case .full: return featureText("Dazu Lager, Züge, Öle und mehr", "Plus bearings, cables, fluids and more")
        }
    }

    var icon: String {
        switch self {
        case .basic: return "shield"
        case .standard: return "checklist"
        case .full: return "wrench.and.screwdriver"
        }
    }
}

/// Was man mit dem Fahrzeug vorhat. Jedes Ziel passt Abstände an oder ergänzt Punkte.
enum CareGoal: String, Codable, CaseIterable, Identifiable {
    case daily, tour, preserve, looks, winter
    var id: String { rawValue }

    var title: String {
        switch self {
        case .daily: return featureText("Täglich fahren", "Daily riding")
        case .tour: return featureText("Lange Touren", "Long tours")
        case .preserve: return featureText("Lange erhalten", "Make it last")
        case .looks: return featureText("Soll glänzen", "Keep it shiny")
        case .winter: return featureText("Winterpause", "Winter break")
        }
    }
}

/// Pflegeplan eines Fahrzeugs. Liegt nur auf dem Gerät.
struct CarePlan: Codable, Equatable {
    var level: CareLevel = .standard
    var goals: [CareGoal] = []

    func has(_ goal: CareGoal) -> Bool { goals.contains(goal) }

    mutating func toggle(_ goal: CareGoal) {
        if let index = goals.firstIndex(of: goal) { goals.remove(at: index) } else { goals.append(goal) }
    }
}

/// Auswahl beim Hinzufügen eines Fahrzeugs.
struct CareSetup: Equatable {
    var plan = CarePlan()
    /// Alles ist heute geprüft: Die Abstände laufen ab jetzt.
    var startFresh = false
    var reminders = false
}

enum CarePlanStore {
    private static func key(_ vehicleId: String) -> String { "rideverse.carePlan." + vehicleId }

    static func plan(_ vehicleId: String) -> CarePlan {
        guard let data = UserDefaults.standard.data(forKey: key(vehicleId)) else { return CarePlan() }
        return (try? JSONDecoder().decode(CarePlan.self, from: data)) ?? CarePlan()
    }

    static func save(_ plan: CarePlan, vehicleId: String) {
        if let data = try? JSONEncoder().encode(plan) { UserDefaults.standard.set(data, forKey: key(vehicleId)) }
    }

    static func remove(_ vehicleId: String) { UserDefaults.standard.removeObject(forKey: key(vehicleId)) }
}

extension MaintenanceTask {
    static let plateId = "plate"

    /// Liste passend zu Fahrzeugart, Pflegestufe und Zielen. Die Werte sind Richtwerte, die Betriebsanleitung geht vor.
    static func list(for category: VehicleCategory, plan: CarePlan = CarePlan(), region: String? = Locale.current.region?.identifier) -> [MaintenanceTask] {
        var tasks = regular(category)
        if plan.level == .basic { tasks = Array(tasks.prefix(2)) }
        if plan.level == .full { tasks += extras(category) }
        for goal in CareGoal.allCases where plan.has(goal) { tasks += additions(goal, category) }
        // Ein Punkt kann aus Stufe und Ziel kommen, steht aber nur einmal in der Liste.
        var seen = Set<String>()
        tasks = tasks.filter { seen.insert($0.id).inserted }
        if plan.has(.daily) { tasks = tasks.map { $0.moreOften() } }
        // Nur in Deutschland: Das Versicherungskennzeichen wechselt jedes Jahr zum 1. März.
        if region == "DE", category == .eScooter || category.isClassic {
            tasks.append(MaintenanceTask(id: plateId, icon: "rectangle.and.text.magnifyingglass", title: featureText("Versicherungskennzeichen (ab 1. März)", "Insurance plate (from 1 March)"), days: 365,
                                         hint: featureText("Neues Kennzeichen besorgen und anschrauben. Das alte gilt nur bis Ende Februar.", "Get the new plate and fit it. The old one is only valid until the end of February.")))
        }
        return tasks
    }

    /// Bei täglicher Fahrt werden Verschleißpunkte früher fällig.
    private func moreOften() -> MaintenanceTask {
        guard days <= 180 else { return self }
        return MaintenanceTask(id: id, icon: icon, title: title, days: max(7, days * 7 / 10), kilometers: kilometers, hint: hint)
    }

    /// Bisherige Liste je Fahrzeugart; die ersten beiden Punkte sind die wichtigsten für die Sicherheit.
    private static func regular(_ category: VehicleCategory) -> [MaintenanceTask] {
        switch category {
        case .stuntScooter: return [headset, cracks, wheels]
        case .car: return [tires, fluids, lights]
        case .eScooter: return [tires, brakes, screws, battery]
        case .eBike: return [tires, brakes, chain, battery]
        case .eMotorcycle: return [tires, brakes, chain, lights]
        case .other: return [tires, brakes, screws]
        case .moped, .simson, .zuendapp, .hercules, .kreidler, .honda: return [tires, brakes, chain, plug]
        }
    }

    private static func extras(_ category: VehicleCategory) -> [MaintenanceTask] {
        switch category {
        case .stuntScooter: return [screws, grip]
        case .car: return [brakes, wipers, battery, airFilter, brakeFluid]
        case .eScooter: return [lights, folding, seals, bearings]
        case .eBike: return [lights, screws, gears, suspension, bearings]
        case .eMotorcycle: return [screws, battery, suspension, bearings, brakeFluid]
        case .other: return [lights, chain, bearings]
        case .moped, .simson, .zuendapp, .hercules, .kreidler, .honda: return [lights, screws, cables, carburetor, ignition, gearOil, bearings]
        }
    }

    private static func additions(_ goal: CareGoal, _ category: VehicleCategory) -> [MaintenanceTask] {
        switch goal {
        case .daily: return category == .stuntScooter ? [screws] : [lights, screws]
        case .tour: return category == .stuntScooter ? [wheels] : [tires, tools]
        case .preserve: return category == .stuntScooter ? [rust, wheels] : [rust, bearings]
        case .looks: return category == .stuntScooter ? [wash] : [wash, polish]
        case .winter:
            if category.isClassic { return [storage, fuelStorage] }
            return category == .stuntScooter || category == .other ? [storage] : [storage, battery]
        }
    }

    // MARK: Einzelne Punkte

    private static var tires: MaintenanceTask { MaintenanceTask(id: "tires", icon: "gauge.medium", title: featureText("Reifendruck und Profil", "Tire pressure and tread"), days: 14, kilometers: 300,
        hint: featureText("Druck bei kaltem Reifen messen. Auf Risse, Nägel und genug Profil achten.", "Measure pressure with cold tires. Look for cracks, nails and enough tread.")) }
    private static var brakes: MaintenanceTask { MaintenanceTask(id: "brakes", icon: "exclamationmark.octagon", title: featureText("Bremsen und Beläge", "Brakes and pads"), days: 60, kilometers: 500,
        hint: featureText("Beläge anschauen, dann im Schritttempo vorne und hinten einzeln bremsen.", "Check the pads, then test front and rear separately at walking pace.")) }
    private static var chain: MaintenanceTask { MaintenanceTask(id: "chain", icon: "link", title: featureText("Kette reinigen und ölen", "Clean and oil the chain"), days: 60, kilometers: 400,
        hint: featureText("Motor aus. Abwischen, dünn ölen, Überschuss abnehmen und die Spannung prüfen.", "Engine off. Wipe, oil thinly, remove excess and check the tension.")) }
    private static var lights: MaintenanceTask { MaintenanceTask(id: "lights", icon: "lightbulb", title: featureText("Licht und Klingel oder Hupe", "Lights and bell or horn"), days: 30,
        hint: featureText("Vorne, hinten und Bremslicht einmal einschalten. Reflektoren abwischen.", "Switch on front, rear and brake light once. Wipe the reflectors.")) }
    private static var screws: MaintenanceTask { MaintenanceTask(id: "screws", icon: "wrench.and.screwdriver", title: featureText("Schrauben und Lenkung", "Bolts and steering"), days: 30, kilometers: 300,
        hint: featureText("Nichts darf wackeln. Mit dem Drehmoment aus der Anleitung nachziehen.", "Nothing may wobble. Tighten to the torque given in the manual.")) }
    private static var battery: MaintenanceTask { MaintenanceTask(id: "battery", icon: "battery.75", title: featureText("Akkustand prüfen (nicht leer lagern)", "Check the battery (never store it empty)"), days: 30,
        hint: featureText("Trocken und nicht im Frost lagern. Beschädigte oder geblähte Akkus nicht mehr benutzen.", "Store dry and frost-free. Stop using damaged or swollen batteries.")) }
    private static var headset: MaintenanceTask { MaintenanceTask(id: "headset", icon: "wrench.and.screwdriver", title: featureText("Kompression, Klemme und Achsen", "Compression, clamp and axles"), days: 14,
        hint: featureText("Vorderrad blockieren und am Lenker rütteln: Es darf kein Spiel geben.", "Block the front wheel and rock the bars: there must be no play.")) }
    private static var cracks: MaintenanceTask { MaintenanceTask(id: "cracks", icon: "magnifyingglass", title: featureText("Deck, Gabel und Lenker auf Risse", "Deck, fork and bars for cracks"), days: 30,
        hint: featureText("Schweißnähte im hellen Licht ansehen. Bei Rissen nicht mehr fahren.", "Look at the welds in bright light. Do not ride with cracks.")) }
    private static var wheels: MaintenanceTask { MaintenanceTask(id: "wheels", icon: "circle.circle", title: featureText("Rollen und Kugellager", "Wheels and bearings"), days: 60,
        hint: featureText("Rollen drehen: Sie sollen leise und lange laufen.", "Spin the wheels: they should run quietly and for long.")) }
    private static var fluids: MaintenanceTask { MaintenanceTask(id: "fluids", icon: "drop", title: featureText("Öl, Kühl- und Wischwasser", "Oil, coolant and washer fluid"), days: 30,
        hint: featureText("Auf ebener Fläche und bei kaltem Motor prüfen.", "Check on level ground with a cold engine.")) }
    private static var plug: MaintenanceTask { MaintenanceTask(id: "plug", icon: "bolt", title: featureText("Zündkerze und Luftfilter", "Spark plug and air filter"), days: 180, kilometers: 1000,
        hint: featureText("Bei kaltem Motor. Rehbraun ist gut, schwarz oder weiß deutet auf eine falsche Einstellung hin.", "With a cold engine. Light brown is good, black or white hints at a wrong setting.")) }
    private static var cables: MaintenanceTask { MaintenanceTask(id: "cables", icon: "slider.horizontal.3", title: featureText("Bowdenzüge ölen und einstellen", "Oil and adjust the cables"), days: 180, kilometers: 1000,
        hint: featureText("Gas, Kupplung und Bremse müssen leicht gehen und von selbst zurückspringen.", "Throttle, clutch and brake must move freely and snap back on their own.")) }
    private static var carburetor: MaintenanceTask { MaintenanceTask(id: "carburetor", icon: "fuelpump", title: featureText("Vergaser und Benzinfilter reinigen", "Clean carburettor and fuel filter"), days: 365, kilometers: 3000,
        hint: featureText("Nur im Freien, Motor kalt, kein Feuer. Benzinhahn vorher schließen.", "Outdoors only, engine cold, no flames. Close the fuel tap first.")) }
    private static var ignition: MaintenanceTask { MaintenanceTask(id: "ignition", icon: "bolt.circle", title: featureText("Zündung prüfen", "Check the ignition"), days: 365, kilometers: 3000,
        hint: featureText("Zündzeitpunkt nach Handbuch prüfen. Bei Unsicherheit in die Werkstatt.", "Check the timing against the manual. If unsure, visit a workshop.")) }
    private static var gearOil: MaintenanceTask { MaintenanceTask(id: "gearOil", icon: "drop.circle", title: featureText("Getriebeöl wechseln", "Change the gear oil"), days: 730, kilometers: 5000,
        hint: featureText("Warm ablassen, Menge und Sorte nach Handbuch einfüllen. Altöl zurückgeben.", "Drain warm, refill amount and grade per manual. Return the old oil.")) }
    private static var bearings: MaintenanceTask { MaintenanceTask(id: "bearings", icon: "circle.circle", title: featureText("Rad- und Lenkkopflager", "Wheel and steering bearings"), days: 365, kilometers: 5000,
        hint: featureText("Rad anheben, drehen und seitlich rütteln: kein Spiel, kein Knirschen.", "Lift the wheel, spin it and rock it sideways: no play, no grinding.")) }
    private static var brakeFluid: MaintenanceTask { MaintenanceTask(id: "brakeFluid", icon: "drop.triangle", title: featureText("Bremsflüssigkeit wechseln lassen", "Have the brake fluid changed"), days: 730,
        hint: featureText("Etwa alle zwei Jahre, am besten in der Werkstatt.", "About every two years, ideally at a workshop.")) }
    private static var folding: MaintenanceTask { MaintenanceTask(id: "folding", icon: "arrow.down.right.and.arrow.up.left", title: featureText("Klappmechanik und Verriegelung", "Folding mechanism and lock"), days: 14, kilometers: 200,
        hint: featureText("Die Sicherung muss fest einrasten. Mit Spiel nicht fahren.", "The lock must click firmly. Do not ride if it has play.")) }
    private static var seals: MaintenanceTask { MaintenanceTask(id: "seals", icon: "drop", title: featureText("Ladebuchse und Dichtungen", "Charging port and seals"), days: 60,
        hint: featureText("Abdeckung sauber und dicht? Nur trocken laden.", "Cover clean and tight? Only charge when dry.")) }
    private static var gears: MaintenanceTask { MaintenanceTask(id: "gears", icon: "gearshape.2", title: featureText("Schaltung einstellen", "Adjust the gears"), days: 120, kilometers: 1000,
        hint: featureText("Alle Gänge durchschalten: Die Kette darf nicht springen.", "Shift through all gears: the chain must not skip.")) }
    private static var suspension: MaintenanceTask { MaintenanceTask(id: "suspension", icon: "arrow.up.and.down", title: featureText("Federung und Dämpfer", "Suspension and dampers"), days: 180, kilometers: 2000,
        hint: featureText("Einfedern lassen und auf Ölspuren achten.", "Compress it and look for oil traces.")) }
    private static var airFilter: MaintenanceTask { MaintenanceTask(id: "airFilter", icon: "wind", title: featureText("Luft- und Innenraumfilter", "Air and cabin filter"), days: 365, kilometers: 15000,
        hint: featureText("Stark verschmutzte Filter ersetzen.", "Replace heavily soiled filters.")) }
    private static var wipers: MaintenanceTask { MaintenanceTask(id: "wipers", icon: "cloud.rain", title: featureText("Scheibenwischer", "Wiper blades"), days: 180,
        hint: featureText("Gummis abwischen. Schlieren bedeuten: Zeit für neue.", "Wipe the rubbers. Streaks mean it is time for new ones.")) }
    private static var grip: MaintenanceTask { MaintenanceTask(id: "grip", icon: "square.grid.3x3", title: featureText("Griptape und Griffe", "Grip tape and grips"), days: 90,
        hint: featureText("Glatte Stellen ersetzen, lose Griffe festkleben.", "Replace smooth spots, glue loose grips.")) }
    private static var tools: MaintenanceTask { MaintenanceTask(id: "tools", icon: "bag", title: featureText("Bordwerkzeug und Flickzeug", "Tool kit and repair kit"), days: 60,
        hint: featureText("Werkzeug, Flickzeug, Pumpe und Warnweste einpacken.", "Pack tools, repair kit, pump and safety vest.")) }
    private static var rust: MaintenanceTask { MaintenanceTask(id: "rust", icon: "shield.lefthalf.filled", title: featureText("Rostschutz und Gummiteile", "Rust protection and rubber parts"), days: 180,
        hint: featureText("Blanke Stellen schützen, Gummis pflegen. Bremsen und Reifen nicht einsprühen.", "Protect bare metal, treat rubber. Never spray brakes or tires.")) }
    private static var wash: MaintenanceTask { MaintenanceTask(id: "wash", icon: "sparkles", title: featureText("Waschen und trocknen", "Wash and dry"), days: 21,
        hint: featureText("Kein Hochdruck auf Lager und Elektrik. Danach kurz die Bremsen testen.", "No pressure washer on bearings or electrics. Test the brakes afterwards.")) }
    private static var polish: MaintenanceTask { MaintenanceTask(id: "polish", icon: "wand.and.stars", title: featureText("Lack und Chrom polieren", "Polish paint and chrome"), days: 90,
        hint: featureText("Erst waschen, dann im Schatten polieren. Nichts auf Reifen und Bremsen bringen.", "Wash first, then polish in the shade. Keep it off tires and brakes.")) }
    private static var storage: MaintenanceTask { MaintenanceTask(id: "storage", icon: "snowflake", title: featureText("Winterfest abstellen", "Prepare for winter storage"), days: 365,
        hint: featureText("Sauber und trocken abstellen, Reifendruck etwas erhöhen, abdecken.", "Store clean and dry, raise tire pressure slightly, cover it.")) }
    private static var fuelStorage: MaintenanceTask { MaintenanceTask(id: "fuelStorage", icon: "fuelpump", title: featureText("Tank und Vergaser für die Pause", "Tank and carburettor for the break"), days: 365,
        hint: featureText("Stahltank voll tanken, Benzinhahn schließen und den Vergaser leer fahren.", "Fill a steel tank, close the fuel tap and run the carburettor dry.")) }
}
