import '../domain/combat.dart';
import '../domain/engine.dart';
import '../domain/events.dart';
import '../domain/fleet.dart';
import '../domain/game_data.dart';
import '../domain/planet.dart';
import '../domain/raid.dart';
import '../domain/resources.dart';
import '../domain/rules.dart';
import '../domain/story.dart';

/// Identifiant du format de sauvegarde exportée.
const saveFormat = 'starmine-save';

/// v2 (V1) : technologies et réglages de production. Une sauvegarde v1 reste lisible.
/// v3 (V2a) : unités et lots du chantier. v4 (V2b) : raids pirates.
/// v5 (V2c) : officiers, compteurs, relevé des raids et technos pirates.
/// v6 : files d'attente. v7 (V2d) : événements ponctuels et effets en cours.
/// v8 (V3a) : champ de débris, missions de recyclage. v9 (V3b) : bases pirates, flottes.
/// v12 : traits de la planète (absents avant : tirés au chargement, spec 16).
const saveVersion = 12;

/// Sauvegarde complète : état de jeu et réglages persistés.
class SaveGame {
  const SaveGame({required this.state, required this.speed, required this.seed});

  final GameState state;
  final double speed;
  final int seed;

  SaveGame copyWith({GameState? state, double? speed}) =>
      SaveGame(state: state ?? this.state, speed: speed ?? this.speed, seed: seed);
}

/// Trait de planète stocké par son nom ; inconnu ou absent : `null` (tiré à nouveau).
TraitEffect? decodeTrait(String? name) =>
    TraitEffect.values.where((e) => e.name == name).firstOrNull;

DateTime fromEpochMs(int ms) => DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);

// --- Événements -------------------------------------------------------------

const buildingDoneType = 'building_done';
const researchDoneType = 'research_done';
const shipyardBatchType = 'shipyard_batch';
const raidDetectedType = 'raid_detected';
const raidArrivalType = 'raid_arrival';
const storyEventType = 'story_event';
const recycleMissionType = 'recycle_mission';
const fleetMissionType = 'fleet_mission';

String eventType(GameEvent event) => switch (event) {
  BuildingDone() => buildingDoneType,
  ResearchDone() => researchDoneType,
  ShipyardBatch() => shipyardBatchType,
  RaidDetected() => raidDetectedType,
  RaidArrival() => raidArrivalType,
  StoryEvent() => storyEventType,
  RecycleMission() => recycleMissionType,
  FleetMission() => fleetMissionType,
};

Map<String, Object?> eventPayload(GameEvent event) => switch (event) {
  BuildingDone() => {'building': event.building.key, ..._orderPayload(event)},
  ResearchDone() => {'tech': event.tech.key, ..._orderPayload(event)},
  ShipyardBatch() => {
    'unit': event.unit.key,
    'ordered': event.ordered,
    'remaining': event.remaining,
    'unit_duration_ms': event.unitDuration.inMilliseconds,
    'started_at': event.startedAt.millisecondsSinceEpoch,
    'unit_cost': encodeResources(event.unitCost),
  },
  RaidDetected() => {
    'arrival_at': event.arrivalAt.millisecondsSinceEpoch,
    'seed': event.seed,
    if (event.base case final base?) ...{
      'base_points': base.points,
      'base_tech': encodeTech(base.tech),
    },
  },
  RaidArrival() => {
    'detected_at': event.detectedAt.millisecondsSinceEpoch,
    'seed': event.seed,
    'fleet': encodeUnits(event.fleet),
    'tech': encodeTech(event.tech),
  },
  StoryEvent() => {
    'seed': event.seed,
    'choice_key': ?event.choiceKey,
    'last_key': ?event.lastKey,
    'stock': event.stock,
    'accrue_at': event.accrueAt.millisecondsSinceEpoch,
    'deadline': ?event.deadline?.millisecondsSinceEpoch,
    'serve_at': ?event.serveAt?.millisecondsSinceEpoch,
  },
  RecycleMission() => {
    'started_at': event.startedAt.millisecondsSinceEpoch,
    'recyclers': event.recyclers,
  },
  FleetMission() => {
    'kind': event.kind.name,
    'target': ?event.target,
    'ships': encodeUnits(event.ships),
    'cargo': encodeResources(event.cargo),
    'returning': event.returning,
    'departed_at': event.departedAt.millisecondsSinceEpoch,
    'speed_percent': event.speedPercent,
    'seed': event.seed,
    if (event.exploreHours > 0) 'explore_hours': event.exploreHours,
    if (event.exploring) 'exploring': true,
    'phase_at': event.phaseAt.millisecondsSinceEpoch,
  },
};

Map<String, Object?> encodeUnits(Map<UnitKind, int> units) => {
  for (final e in units.entries)
    if (e.value > 0) e.key.key: e.value,
};

Map<UnitKind, int> decodeUnits(Map<String, Object?> m) => {
  for (final e in m.entries) UnitKind.fromKey(e.key): (e.value as num?)?.toInt() ?? 0,
};

Map<String, Object?> encodeQueued(QueuedOrder q) => switch (q) {
  QueuedLevel(:final item) => {'item': item.key},
  QueuedBatch(:final unit, :final count) => {'unit': unit.key, 'count': count},
};

QueuedOrder decodeQueued(int id, Map<String, Object?> m) => m['unit'] == null
    ? QueuedLevel(id, Unlockable.fromKey(_string(m, 'item')))
    : QueuedBatch(id, UnitKind.fromKey(_string(m, 'unit')), _int(m, 'count'));

Map<String, Object?> encodeBase(PirateBase b) => {
  'index': b.index,
  'seed': b.seed,
  'generation': b.generation,
  'stock_fraction': b.stockFraction,
  'stock_at': b.stockAt.millisecondsSinceEpoch,
  if (b.survivors case final s?) 'survivors': encodeUnits(s),
  'survivors_until': ?b.survivorsUntil?.millisecondsSinceEpoch,
  'destroyed_until': ?b.destroyedUntil?.millisecondsSinceEpoch,
  'debris': encodeResources(b.debris),
  if (b.spy case final spy?)
    'spy': {
      'at': spy.at.millisecondsSinceEpoch,
      'generation': ?spy.generation,
      if (spy.resources case final r?) 'resources': encodeResources(r),
      if (spy.ships case final u?) 'ships': encodeUnits(u),
      if (spy.defenses case final u?) 'defenses': encodeUnits(u),
      if (spy.tech case final t?) 'tech': encodeTech(t),
    },
};

DateTime? _optTime(Map<String, Object?> m, String key) =>
    m[key] == null ? null : fromEpochMs(_int(m, key));

PirateBase decodeBase(Map<String, Object?> m) {
  final spy = m['spy'] == null ? null : _map(m, 'spy');
  return PirateBase(
    index: _int(m, 'index'),
    seed: _int(m, 'seed'),
    generation: _int(m, 'generation'),
    stockFraction: _double(m, 'stock_fraction'),
    stockAt: fromEpochMs(_int(m, 'stock_at')),
    survivors: m['survivors'] == null ? null : decodeUnits(_map(m, 'survivors')),
    survivorsUntil: _optTime(m, 'survivors_until'),
    destroyedUntil: _optTime(m, 'destroyed_until'),
    debris: decodeResources(_map(m, 'debris')),
    spy: spy == null
        ? null
        : SpyReport(
            at: fromEpochMs(_int(spy, 'at')),
            generation: spy['generation'] == null ? null : _int(spy, 'generation'),
            resources: spy['resources'] == null ? null : decodeResources(_map(spy, 'resources')),
            ships: spy['ships'] == null ? null : decodeUnits(_map(spy, 'ships')),
            defenses: spy['defenses'] == null ? null : decodeUnits(_map(spy, 'defenses')),
            tech: spy['tech'] == null ? null : decodeTech(_map(spy, 'tech')),
          ),
  );
}

Map<String, Object?> encodeEffect(ActiveEffect e) => {
  'source': e.source,
  'type': e.type.name,
  'resource': ?e.resource?.name,
  'value': e.value,
  'ends_at': e.endsAt.millisecondsSinceEpoch,
};

ActiveEffect decodeEffect(Map<String, Object?> m) => ActiveEffect(
  source: _string(m, 'source'),
  type: StoryEffectType.values.byName(_string(m, 'type')),
  resource: m['resource'] == null ? null : ResourceKind.values.byName(_string(m, 'resource')),
  value: _double(m, 'value'),
  endsAt: fromEpochMs(_int(m, 'ends_at')),
);

Map<String, Object?> encodeTech(TechLevels tech) => {
  for (final e in tech.entries)
    if (e.value > 0) e.key.key: e.value,
};

TechLevels decodeTech(Map<String, Object?> m) => {
  for (final e in m.entries) TechKind.fromKey(e.key): (e.value as num?)?.toInt() ?? 0,
};

Map<String, Object?> _orderPayload(OrderDone e) => {
  'target_level': e.targetLevel,
  'started_at': e.startedAt.millisecondsSinceEpoch,
  'cost': encodeResources(e.cost),
};

GameEvent decodeEvent({
  required int id,
  required int planetId,
  required String type,
  required int dueAtMs,
  required Map<String, Object?> payload,
}) {
  switch (type) {
    case buildingDoneType:
      return BuildingDone(
        id: id,
        planetId: planetId,
        dueAt: fromEpochMs(dueAtMs),
        startedAt: fromEpochMs(_int(payload, 'started_at')),
        building: BuildingKind.fromKey(_string(payload, 'building')),
        targetLevel: _int(payload, 'target_level'),
        cost: decodeResources(_map(payload, 'cost')),
      );
    case researchDoneType:
      return ResearchDone(
        id: id,
        planetId: planetId,
        dueAt: fromEpochMs(dueAtMs),
        startedAt: fromEpochMs(_int(payload, 'started_at')),
        tech: TechKind.fromKey(_string(payload, 'tech')),
        targetLevel: _int(payload, 'target_level'),
        cost: decodeResources(_map(payload, 'cost')),
      );
    case shipyardBatchType:
      return ShipyardBatch(
        id: id,
        planetId: planetId,
        dueAt: fromEpochMs(dueAtMs),
        startedAt: fromEpochMs(_int(payload, 'started_at')),
        unit: UnitKind.fromKey(_string(payload, 'unit')),
        ordered: _int(payload, 'ordered'),
        remaining: _int(payload, 'remaining'),
        unitDuration: Duration(milliseconds: _int(payload, 'unit_duration_ms')),
        unitCost: decodeResources(_map(payload, 'unit_cost')),
      );
    case raidDetectedType:
      return RaidDetected(
        id: id,
        planetId: planetId,
        dueAt: fromEpochMs(dueAtMs),
        arrivalAt: fromEpochMs(_int(payload, 'arrival_at')),
        seed: _int(payload, 'seed'),
        // Absent avant la V2c : relevé pris à la détection.
        base: payload['base_points'] == null
            ? null
            : RaidBase(
                points: _double(payload, 'base_points'),
                tech: decodeTech(_map(payload, 'base_tech')),
              ),
      );
    case raidArrivalType:
      return RaidArrival(
        id: id,
        planetId: planetId,
        dueAt: fromEpochMs(dueAtMs),
        detectedAt: fromEpochMs(_int(payload, 'detected_at')),
        seed: _int(payload, 'seed'),
        fleet: decodeUnits(_map(payload, 'fleet')),
        tech: payload['tech'] == null ? const {} : decodeTech(_map(payload, 'tech')),
      );
    case recycleMissionType:
      return RecycleMission(
        id: id,
        planetId: planetId,
        dueAt: fromEpochMs(dueAtMs),
        startedAt: fromEpochMs(_int(payload, 'started_at')),
        recyclers: _int(payload, 'recyclers'),
      );
    case fleetMissionType:
      return FleetMission(
        id: id,
        planetId: planetId,
        dueAt: fromEpochMs(dueAtMs),
        kind: MissionKind.values.byName(_string(payload, 'kind')),
        target: (payload['target'] as num?)?.toInt(),
        ships: decodeUnits(_map(payload, 'ships')),
        cargo: decodeResources(_map(payload, 'cargo')),
        returning: payload['returning'] == true,
        departedAt: fromEpochMs(_int(payload, 'departed_at')),
        speedPercent: _int(payload, 'speed_percent'),
        seed: _int(payload, 'seed'),
        exploreHours: (payload['explore_hours'] as num?)?.toDouble() ?? 0,
        exploring: payload['exploring'] == true,
        // Absent avant la v11 : début de phase = départ.
        phaseAt: payload['phase_at'] == null ? null : fromEpochMs(_int(payload, 'phase_at')),
      );
    case storyEventType:
      return StoryEvent(
        id: id,
        planetId: planetId,
        dueAt: fromEpochMs(dueAtMs),
        seed: _int(payload, 'seed'),
        choiceKey: payload['choice_key'] as String?,
        lastKey: payload['last_key'] as String?,
        // Absents avant la V2e : stock vide, échéances = dueAt.
        stock: (payload['stock'] as num?)?.toInt() ?? 0,
        accrueAt: payload['accrue_at'] == null ? null : fromEpochMs(_int(payload, 'accrue_at')),
        deadline: payload['deadline'] == null ? null : fromEpochMs(_int(payload, 'deadline')),
        serveAt: payload['serve_at'] == null ? null : fromEpochMs(_int(payload, 'serve_at')),
      );
    default:
      throw FormatException('Type d’événement inconnu : $type');
  }
}

Map<String, Object?> encodeResources(Resources r) => {
  'metal': r.metal,
  'crystal': r.crystal,
  'deuterium': r.deuterium,
};

Resources decodeResources(Map<String, Object?> m) => Resources(
  metal: _double(m, 'metal'),
  crystal: _double(m, 'crystal'),
  deuterium: _double(m, 'deuterium'),
);

// --- Sauvegarde complète -----------------------------------------------------

Map<String, Object?> encodeSave(SaveGame save, {required DateTime exportedAt}) {
  final p = save.state.planet;
  return {
    'format': saveFormat,
    'version': saveVersion,
    'exported_at': exportedAt.toUtc().toIso8601String(),
    'game_speed': save.speed,
    'rng_seed': save.seed,
    'planet': {
      'id': p.id,
      'name': p.name,
      'temp_max': p.tempMax,
      'boon': ?p.boon?.name,
      'flaw': ?p.flaw?.name,
      'last_update': p.lastUpdate.millisecondsSinceEpoch,
      'resources': encodeResources(p.resources),
      'debris': encodeResources(p.debris),
      'buildings': {for (final e in p.levels.entries) e.key.key: e.value},
      'production_percent': {for (final e in p.percents.entries) e.key.key: e.value},
      'units': {
        for (final e in p.units.entries)
          if (e.value > 0) e.key.key: e.value,
      },
    },
    'research': {for (final e in save.state.research.entries) e.key.key: e.value},
    'officers': {
      for (final e in save.state.officers.entries)
        if (e.value > 0) e.key.key: e.value,
    },
    'counters': {for (final e in save.state.counters.entries) e.key.key: e.value},
    'queue': [
      for (final q in save.state.queue) {'id': q.id, ...encodeQueued(q)},
    ],
    'effects': [for (final e in save.state.effects) encodeEffect(e)],
    'bases': [for (final b in save.state.bases) encodeBase(b)],
    'events': [
      for (final e in save.state.pending)
        {
          'id': e.id,
          'planet_id': e.planetId,
          'type': eventType(e),
          'due_at': e.dueAt.millisecondsSinceEpoch,
          'payload': eventPayload(e),
        },
    ],
  };
}

SaveGame decodeSave(Map<String, Object?> json) {
  if (json['format'] != saveFormat) {
    throw const FormatException('Ce fichier n’est pas une sauvegarde Starmine');
  }
  final version = _int(json, 'version');
  if (version > saveVersion) {
    throw FormatException('Sauvegarde v$version, plus récente que l’app (v$saveVersion)');
  }
  final p = _map(json, 'planet');
  final buildings = _map(p, 'buildings');
  // Absents en v1 : réglages à 100 %, technos à 0.
  final percents = p['production_percent'] == null
      ? const <String, Object?>{}
      : _map(p, 'production_percent');
  final units = p['units'] == null ? const <String, Object?>{} : _map(p, 'units');
  final research = json['research'] == null ? const <String, Object?>{} : _map(json, 'research');
  // Absents avant la v5 : aucun officier, compteurs à 0.
  final officers = json['officers'] == null ? const <String, Object?>{} : _map(json, 'officers');
  final counters = json['counters'] == null ? const <String, Object?>{} : _map(json, 'counters');
  // Absente avant la v6 : file vide.
  final queue = json['queue'] == null ? const <Object?>[] : _list(json, 'queue');
  // Absents avant la v7 : aucun effet en cours.
  final effects = json['effects'] == null ? const <Object?>[] : _list(json, 'effects');
  // Absentes avant la v9 : créées au chargement.
  final bases = json['bases'] == null ? const <Object?>[] : _list(json, 'bases');
  final planet = Planet(
    id: _int(p, 'id'),
    name: _string(p, 'name'),
    tempMax: _int(p, 'temp_max'),
    // Absents avant la v12.
    boon: decodeTrait(p['boon'] as String?),
    flaw: decodeTrait(p['flaw'] as String?),
    lastUpdate: fromEpochMs(_int(p, 'last_update')),
    resources: decodeResources(_map(p, 'resources')),
    // Absent avant la v8.
    debris: p['debris'] == null ? Resources.zero : decodeResources(_map(p, 'debris')),
    levels: {
      for (final e in buildings.entries)
        BuildingKind.fromKey(e.key): (e.value as num?)?.toInt() ?? 0,
    },
    percents: {
      for (final e in percents.entries)
        BuildingKind.fromKey(e.key): (e.value as num?)?.toInt() ?? 100,
    },
    units: {
      for (final e in units.entries) UnitKind.fromKey(e.key): (e.value as num?)?.toInt() ?? 0,
    },
  );
  final events = [for (final raw in _list(json, 'events')) _decodeSavedEvent(raw)];
  return SaveGame(
    state: GameState(
      planet: planet,
      research: {
        for (final e in research.entries) TechKind.fromKey(e.key): (e.value as num?)?.toInt() ?? 0,
      },
      pending: events,
      officers: {
        for (final e in officers.entries)
          OfficerKind.fromKey(e.key): (e.value as num?)?.toInt() ?? 0,
      },
      counters: {
        for (final e in counters.entries) ?Counter.tryKey(e.key): (e.value as num?)?.toInt() ?? 0,
      },
      queue: [
        for (final raw in queue)
          decodeQueued(_int(_asMap(raw, 'queue[]'), 'id'), _asMap(raw, 'queue[]')),
      ],
      effects: [for (final raw in effects) decodeEffect(_asMap(raw, 'effects[]'))],
      bases: [for (final raw in bases) decodeBase(_asMap(raw, 'bases[]'))],
    ),
    speed: _double(json, 'game_speed'),
    seed: _int(json, 'rng_seed'),
  );
}

GameEvent _decodeSavedEvent(Object? raw) {
  final e = _asMap(raw, 'events[]');
  return decodeEvent(
    id: _int(e, 'id'),
    planetId: _int(e, 'planet_id'),
    type: _string(e, 'type'),
    dueAtMs: _int(e, 'due_at'),
    payload: _map(e, 'payload'),
  );
}

// --- Lecture typée ------------------------------------------------------------

Map<String, Object?> _map(Map<String, Object?> m, String key) => _asMap(m[key], key);

Map<String, Object?> _asMap(Object? v, String key) {
  if (v is Map) return v.map((k, v) => MapEntry(k.toString(), v));
  throw FormatException('« $key » doit être un objet');
}

List<Object?> _list(Map<String, Object?> m, String key) {
  final v = m[key];
  if (v is List) return v.cast<Object?>();
  throw FormatException('« $key » doit être une liste');
}

int _int(Map<String, Object?> m, String key) {
  final v = m[key];
  if (v is num) return v.toInt();
  throw FormatException('« $key » doit être un entier');
}

double _double(Map<String, Object?> m, String key) {
  final v = m[key];
  if (v is num) return v.toDouble();
  throw FormatException('« $key » doit être un nombre');
}

String _string(Map<String, Object?> m, String key) {
  final v = m[key];
  if (v is String) return v;
  throw FormatException('« $key » doit être une chaîne');
}

// --- Rapports de combat --------------------------------------------------------

Map<String, Object?> encodeReport(RaidReport r) => {
  'at': r.at.millisecondsSinceEpoch,
  'winner': r.winner.name,
  'rounds': r.rounds,
  'attacker_start': encodeUnits(r.attackerStart),
  'attacker_left': encodeUnits(r.attackerLeft),
  'defender_start': encodeUnits(r.defenderStart),
  'defender_left': encodeUnits(r.defenderLeft),
  'rebuilt': encodeUnits(r.rebuilt),
  'loot': encodeResources(r.loot),
  if (r.debris != Resources.zero) 'debris': encodeResources(r.debris),
  'base_name': ?r.baseName,
  if (r.expedition case final e?) 'expedition': e.key,
  if (r.found.isNotEmpty) 'found': encodeUnits(r.found),
  if (r.patrol) 'patrol': true,
  if (r.attackerStrength case final a?) 'attacker_strength': _encodeStrength(a),
  if (r.defenderStrength case final d?) 'defender_strength': _encodeStrength(d),
  'round_details': [
    for (final round in r.roundDetails)
      {
        'attacker': _encodeVolley(round.attacker),
        'defender': _encodeVolley(round.defender),
        'attacker_left': encodeUnits(round.attackerLeft),
        'defender_left': encodeUnits(round.defenderLeft),
      },
  ],
};

Map<String, Object?> _encodeStrength(SideStrength s) => {
  'units': s.units,
  'attack': s.attack,
  'shield': s.shield,
  'hull': s.hull,
};

SideStrength _decodeStrength(Map<String, Object?> m) => SideStrength(
  units: _int(m, 'units'),
  attack: _double(m, 'attack'),
  shield: _double(m, 'shield'),
  hull: _double(m, 'hull'),
);

Map<String, Object?> _encodeVolley(Volley v) => {
  'shots': v.shots,
  'fired': v.fired,
  'to_shields': v.toShields,
  'to_hull': v.toHull,
};

Volley _decodeVolley(Map<String, Object?> m) => Volley(
  shots: _int(m, 'shots'),
  fired: _double(m, 'fired'),
  toShields: _double(m, 'to_shields'),
  toHull: _double(m, 'to_hull'),
);

CombatRound _decodeRound(Object? raw) {
  final m = _asMap(raw, 'round_details[]');
  return CombatRound(
    attacker: _decodeVolley(_map(m, 'attacker')),
    defender: _decodeVolley(_map(m, 'defender')),
    attackerLeft: decodeUnits(_map(m, 'attacker_left')),
    defenderLeft: decodeUnits(_map(m, 'defender_left')),
  );
}

RaidReport decodeReport(Map<String, Object?> m) => RaidReport(
  at: fromEpochMs(_int(m, 'at')),
  winner: CombatWinner.values.byName(_string(m, 'winner')),
  rounds: _int(m, 'rounds'),
  attackerStart: decodeUnits(_map(m, 'attacker_start')),
  attackerLeft: decodeUnits(_map(m, 'attacker_left')),
  defenderStart: decodeUnits(_map(m, 'defender_start')),
  defenderLeft: decodeUnits(_map(m, 'defender_left')),
  rebuilt: decodeUnits(_map(m, 'rebuilt')),
  loot: decodeResources(_map(m, 'loot')),
  debris: m['debris'] == null ? Resources.zero : decodeResources(_map(m, 'debris')),
  baseName: m['base_name'] as String?,
  expedition: m['expedition'] == null ? null : ExpeditionOutcome.fromKey(_string(m, 'expedition')),
  found: m['found'] == null ? const {} : decodeUnits(_map(m, 'found')),
  patrol: m['patrol'] == true,
  // Absents des rapports antérieurs.
  attackerStrength: m['attacker_strength'] == null
      ? null
      : _decodeStrength(_map(m, 'attacker_strength')),
  defenderStrength: m['defender_strength'] == null
      ? null
      : _decodeStrength(_map(m, 'defender_strength')),
  roundDetails: m['round_details'] == null
      ? const []
      : [for (final raw in _list(m, 'round_details')) _decodeRound(raw)],
);
