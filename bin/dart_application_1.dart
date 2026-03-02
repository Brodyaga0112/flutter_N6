import 'dart:io';
import 'dart:math';
import 'dart:async';
import 'dart:isolate';

const String unknown = '-'; // необстрелянные клетки (раньше ~, потом #)
const String miss = 'X'; // промахи и вокруг потопленных
const String hit = '*'; // попадание
const String shipVisible = 'X'; // символ корабля при показе своего поля
const String sunkAround = 'X'; // вокруг потопленного

const int boardSize = 10;
final List<int> shipSizes = [4, 3, 3, 2, 2, 2, 1, 1, 1, 1];

enum CellState { empty, ship, hit, miss, sunkAround }

enum GameMode { playerVsAI, playerVsPlayer }

class ShipPlacementTask {
  final int boardSize;
  final List<int> shipSizes;
  final int seed;
  ShipPlacementTask(this.boardSize, this.shipSizes, this.seed);
}

class ShipPlacementResult {
  final List<Map<String, dynamic>> placedShips;
  final List<List<CellState>> grid;
  ShipPlacementResult(this.placedShips, this.grid);
}

class PlayerStats {
  String name;
  int hits = 0;
  int misses = 0;
  int shipsDestroyed = 0;
  int shipsLost = 0;
  int shipsRemaining = 0;
  int totalShots = 0;

  PlayerStats(this.name);

  @override
  String toString() {
    return '''
$name:
  - Уничтожено кораблей противника: $shipsDestroyed
  - Потеряно своих кораблей: $shipsLost
  - Осталось своих кораблей: $shipsRemaining
  - Всего выстрелов: $totalShots
  - Попадания: $hits
  - Промахи: $misses
  - Точность: ${totalShots > 0 ? ((hits / totalShots) * 100).toStringAsFixed(1) : 0}%
''';
  }
}

class Board {
  late List<List<CellState>> grid;
  late List<Ship> ships;
  int shipsLeft = shipSizes.length;

  Board() {
    grid = List.generate(
      boardSize,
      (_) => List.filled(boardSize, CellState.empty),
    );
    ships = [];
  }

  Board.fromPlacementResult(ShipPlacementResult result) {
    grid = result.grid;
    ships = [];
    for (var shipData in result.placedShips) {
      ships.add(
        Ship(
          shipData['row'],
          shipData['col'],
          shipData['size'],
          shipData['horizontal'],
        ),
      );
    }
    shipsLeft = ships.length;
  }

  static Future<Board> createBoardAsync({int? seed}) async {
    final receivePort = ReceivePort();
    final task = ShipPlacementTask(
      boardSize,
      shipSizes,
      seed ?? Random().nextInt(10000),
    );
    await Isolate.spawn(_placeShipsInIsolate, [receivePort.sendPort, task]);
    final result = await receivePort.first as ShipPlacementResult;
    receivePort.close();
    return Board.fromPlacementResult(result);
  }

  static void _placeShipsInIsolate(List<dynamic> args) {
    final sendPort = args[0] as SendPort;
    final task = args[1] as ShipPlacementTask;

    final random = Random(task.seed);
    final List<Map<String, dynamic>> placedShips = [];
    final grid = List.generate(
      task.boardSize,
      (_) => List.filled(task.boardSize, CellState.empty),
    );

    for (int size in task.shipSizes) {
      bool placed = false;
      while (!placed) {
        int row = random.nextInt(task.boardSize);
        int col = random.nextInt(task.boardSize);
        bool horizontal = random.nextBool();

        if (_canPlaceShipInIsolate(
          grid,
          row,
          col,
          size,
          horizontal,
          task.boardSize,
        )) {
          _placeShipInIsolate(grid, placedShips, row, col, size, horizontal);
          placed = true;
        }
      }
    }
    sendPort.send(ShipPlacementResult(placedShips, grid));
  }

  static bool _canPlaceShipInIsolate(
    List<List<CellState>> grid,
    int row,
    int col,
    int size,
    bool horizontal,
    int boardSize,
  ) {
    if (horizontal) {
      if (col + size > boardSize) return false;
      for (int i = 0; i < size; i++) {
        if (grid[row][col + i] != CellState.empty) return false;
        for (int dr = -1; dr <= 1; dr++) {
          for (int dc = -1; dc <= 1; dc++) {
            int nr = row + dr;
            int nc = col + i + dc;
            if (nr >= 0 &&
                nr < boardSize &&
                nc >= 0 &&
                nc < boardSize &&
                grid[nr][nc] == CellState.ship) {
              return false;
            }
          }
        }
      }
    } else {
      if (row + size > boardSize) return false;
      for (int i = 0; i < size; i++) {
        if (grid[row + i][col] != CellState.empty) return false;
        for (int dr = -1; dr <= 1; dr++) {
          for (int dc = -1; dc <= 1; dc++) {
            int nr = row + i + dr;
            int nc = col + dc;
            if (nr >= 0 &&
                nr < boardSize &&
                nc >= 0 &&
                nc < boardSize &&
                grid[nr][nc] == CellState.ship) {
              return false;
            }
          }
        }
      }
    }
    return true;
  }

  static void _placeShipInIsolate(
    List<List<CellState>> grid,
    List<Map<String, dynamic>> placedShips,
    int row,
    int col,
    int size,
    bool horizontal,
  ) {
    placedShips.add({
      'row': row,
      'col': col,
      'size': size,
      'horizontal': horizontal,
    });
    if (horizontal) {
      for (int i = 0; i < size; i++) {
        grid[row][col + i] = CellState.ship;
      }
    } else {
      for (int i = 0; i < size; i++) {
        grid[row + i][col] = CellState.ship;
      }
    }
  }

  void placeShipsRandomly() {
    final random = Random();
    for (int size in shipSizes) {
      bool placed = false;
      while (!placed) {
        int row = random.nextInt(boardSize);
        int col = random.nextInt(boardSize);
        bool horizontal = random.nextBool();
        if (canPlaceShip(row, col, size, horizontal)) {
          placeShip(row, col, size, horizontal);
          placed = true;
        }
      }
    }
  }

  bool canPlaceShip(int row, int col, int size, bool horizontal) {
    if (horizontal) {
      if (col + size > boardSize) return false;
      for (int i = 0; i < size; i++) {
        if (grid[row][col + i] != CellState.empty) return false;
        for (int dr = -1; dr <= 1; dr++) {
          for (int dc = -1; dc <= 1; dc++) {
            int nr = row + dr;
            int nc = col + i + dc;
            if (nr >= 0 &&
                nr < boardSize &&
                nc >= 0 &&
                nc < boardSize &&
                grid[nr][nc] == CellState.ship) {
              return false;
            }
          }
        }
      }
    } else {
      if (row + size > boardSize) return false;
      for (int i = 0; i < size; i++) {
        if (grid[row + i][col] != CellState.empty) return false;
        for (int dr = -1; dr <= 1; dr++) {
          for (int dc = -1; dc <= 1; dc++) {
            int nr = row + i + dr;
            int nc = col + dc;
            if (nr >= 0 &&
                nr < boardSize &&
                nc >= 0 &&
                nc < boardSize &&
                grid[nr][nc] == CellState.ship) {
              return false;
            }
          }
        }
      }
    }
    return true;
  }

  void placeShip(int row, int col, int size, bool horizontal) {
    final ship = Ship(row, col, size, horizontal);
    ships.add(ship);
    if (horizontal) {
      for (int i = 0; i < size; i++) {
        grid[row][col + i] = CellState.ship;
      }
    } else {
      for (int i = 0; i < size; i++) {
        grid[row + i][col] = CellState.ship;
      }
    }
  }

  bool shoot(int row, int col) {
    if (row < 0 || row >= boardSize || col < 0 || col >= boardSize)
      return false;
    if (grid[row][col] == CellState.hit ||
        grid[row][col] == CellState.miss ||
        grid[row][col] == CellState.sunkAround) {
      return false;
    }
    if (grid[row][col] == CellState.ship) {
      grid[row][col] = CellState.hit;
      final ship = getShipAt(row, col);
      if (ship != null) {
        ship.hits++;
        if (ship.isSunk()) {
          shipsLeft--;
          markAroundSunkShip(ship);
        }
      }
      return true;
    } else {
      grid[row][col] = CellState.miss;
      return false;
    }
  }

  Ship? getShipAt(int row, int col) {
    for (var ship in ships) {
      if (ship.contains(row, col)) return ship;
    }
    return null;
  }

  void markAroundSunkShip(Ship ship) {
    final minRow = max(0, ship.row - 1);
    final maxRow = min(
      boardSize - 1,
      ship.row + (ship.horizontal ? 0 : ship.size - 1) + 1,
    );
    final minCol = max(0, ship.col - 1);
    final maxCol = min(
      boardSize - 1,
      ship.col + (ship.horizontal ? ship.size - 1 : 0) + 1,
    );

    for (int r = minRow; r <= maxRow; r++) {
      for (int c = minCol; c <= maxCol; c++) {
        if (grid[r][c] == CellState.empty) {
          grid[r][c] = CellState.sunkAround;
        }
      }
    }
  }

  void display(bool showShips, {String title = ''}) {
    if (title.isNotEmpty) {
      print('=== $title ===');
    }
    print('  A B C D E F G H I J');
    for (int i = 0; i < boardSize; i++) {
      stdout.write('${i + 1 < 10 ? ' ' : ''}${i + 1}');
      for (int j = 0; j < boardSize; j++) {
        String symbol;
        switch (grid[i][j]) {
          case CellState.empty:
            symbol = unknown; // -
            break;
          case CellState.ship:
            symbol = showShips
                ? shipVisible
                : unknown; // X если своё поле, иначе -
            break;
          case CellState.hit:
            symbol = hit; // *
            break;
          case CellState.miss:
            symbol = miss; // X
            break;
          case CellState.sunkAround:
            symbol = miss; // X
            break;
        }
        stdout.write(' $symbol');
      }
      print('');
    }
    print('');
  }

  bool isDefeated() {
    return shipsLeft == 0;
  }
}

class Ship {
  final int row;
  final int col;
  final int size;
  final bool horizontal;
  int hits = 0;

  Ship(this.row, this.col, this.size, this.horizontal);

  bool contains(int r, int c) {
    if (horizontal) {
      return r == row && c >= col && c < col + size;
    } else {
      return c == col && r >= row && r < row + size;
    }
  }

  bool isSunk() {
    return hits == size;
  }
}

abstract class Player {
  String name;
  Board ownBoard;
  Board trackingBoard;
  PlayerStats stats;
  final StreamController<String> eventController;

  Player(this.name)
    : ownBoard = Board(),
      trackingBoard = Board(),
      stats = PlayerStats(name),
      eventController = StreamController<String>.broadcast();

  Stream<String> get events => eventController.stream;

  void placeShips();
  Future<List<int>> getShotCoordinates();
  Future<bool> makeMove(Player opponent);

  void updateStats(bool hit, bool shipSunk, Player opponent) {
    stats.totalShots++;
    if (hit) {
      stats.hits++;
      if (shipSunk) {
        stats.shipsDestroyed++;
        opponent.stats.shipsLost++;
      }
    } else {
      stats.misses++;
    }
  }

  void dispose() {
    eventController.close();
  }
}

class HumanPlayer extends Player {
  HumanPlayer(String name) : super(name);

  @override
  void placeShips() {
    print('$name, выберите способ расстановки кораблей:');
    print('1 - Вручную');
    print('2 - Случайно');
    String choice = stdin.readLineSync()!.trim();
    if (choice == '2') {
      ownBoard.placeShipsRandomly();
      ownBoard.display(true, title: 'Ваше поле');
    } else if (choice == '1') {
      print('Ручная расстановка.');
      ownBoard.display(true, title: 'Ваше поле');
      for (int size in shipSizes) {
        bool placed = false;
        while (!placed) {
          print(
            'Расставьте корабль размером $size. Введите координату начала (например, A1): ',
          );
          List<int> coords = getPlacementCoordinates();
          int row = coords[0];
          int col = coords[1];
          bool horizontal = true;
          if (size > 1) {
            print('Направление: 1 - горизонтально, 2 - вертикально: ');
            String dir = stdin.readLineSync()!.trim();
            horizontal = dir == '1';
          }
          if (ownBoard.canPlaceShip(row, col, size, horizontal)) {
            ownBoard.placeShip(row, col, size, horizontal);
            placed = true;
            ownBoard.display(true, title: 'Ваше поле');
          } else {
            print('Нельзя разместить корабль здесь. Попробуйте снова.');
          }
        }
      }
    } else {
      print('Некорректный выбор. Используется случайная расстановка.');
      ownBoard.placeShipsRandomly();
      ownBoard.display(true, title: 'Ваше поле');
    }
  }

  List<int> getPlacementCoordinates() {
    while (true) {
      try {
        String input = stdin.readLineSync()!.trim().toUpperCase();
        if (input.length < 2) throw Exception();
        int col = input.codeUnitAt(0) - 'A'.codeUnitAt(0);
        int row = int.parse(input.substring(1)) - 1;
        if (row >= 0 && row < boardSize && col >= 0 && col < boardSize) {
          return [row, col];
        }
        throw Exception();
      } catch (e) {
        print('Некорректный ввод. Попробуйте снова (A-J, 1-10).');
      }
    }
  }

  @override
  Future<List<int>> getShotCoordinates() async {
    await Future.delayed(Duration(milliseconds: 100));
    while (true) {
      try {
        print('$name, введите координаты выстрела (например, A5): ');
        String input = stdin.readLineSync()!.trim().toUpperCase();
        if (input.length < 2) throw Exception();
        int col = input.codeUnitAt(0) - 'A'.codeUnitAt(0);
        int row = int.parse(input.substring(1)) - 1;
        if (row >= 0 && row < boardSize && col >= 0 && col < boardSize) {
          return [row, col];
        }
        throw Exception();
      } catch (e) {
        print('Некорректный ввод. Попробуйте снова (A-J, 1-10).');
      }
    }
  }

  @override
  Future<bool> makeMove(Player opponent) async {
    ownBoard.display(true, title: 'Поле игрока $name');
    trackingBoard.display(false, title: 'Поле противника');
    List<int> coords = await getShotCoordinates();
    int row = coords[0];
    int col = coords[1];
    bool hit = opponent.ownBoard.shoot(row, col);

    Ship? ship = opponent.ownBoard.getShipAt(row, col);
    bool shipSunk = ship != null && ship.isSunk();
    updateStats(hit, shipSunk, opponent);

    trackingBoard.grid[row][col] = hit ? CellState.hit : CellState.miss;
    if (hit) {
      if (shipSunk) {
        print(
          'Корабль потоплен! Осталось кораблей: ${opponent.ownBoard.shipsLeft}',
        );
        int minRow = max(0, ship.row - 1);
        int maxRow = min(
          boardSize - 1,
          ship.row + (ship.horizontal ? 0 : ship.size - 1) + 1,
        );
        int minCol = max(0, ship.col - 1);
        int maxCol = min(
          boardSize - 1,
          ship.col + (ship.horizontal ? ship.size - 1 : 0) + 1,
        );
        for (int r = minRow; r <= maxRow; r++) {
          for (int c = minCol; c <= maxCol; c++) {
            if (trackingBoard.grid[r][c] == CellState.empty) {
              trackingBoard.grid[r][c] = CellState.sunkAround;
            }
          }
        }
      }
      eventController.add('Попадание в $row:$col');
    } else {
      eventController.add('Промах в $row:$col');
    }
    print(hit ? 'Попадание!' : 'Промах!');
    return hit;
  }
}

class AIPlayer extends Player {
  final Random random = Random();
  Set<String> shotPositions = {};

  AIPlayer() : super('ИИ');

  @override
  void placeShips() {
    ownBoard.placeShipsRandomly();
  }

  @override
  Future<List<int>> getShotCoordinates() async {
    await Future.delayed(Duration(milliseconds: 500));
    int row, col;
    do {
      row = random.nextInt(boardSize);
      col = random.nextInt(boardSize);
    } while (shotPositions.contains('$row-$col'));
    return [row, col];
  }

  @override
  Future<bool> makeMove(Player opponent) async {
    List<int> coords = await getShotCoordinates();
    int row = coords[0];
    int col = coords[1];
    bool hit = opponent.ownBoard.shoot(row, col);

    Ship? ship = opponent.ownBoard.getShipAt(row, col);
    bool shipSunk = ship != null && ship.isSunk();
    updateStats(hit, shipSunk, opponent);

    shotPositions.add('${row}-${col}');
    if (hit) {
      if (shipSunk) {
        print(
          'ИИ потопил корабль! Осталось кораблей: ${opponent.ownBoard.shipsLeft}',
        );
      }
      eventController.add('ИИ попал в $row:$col');
    } else {
      eventController.add('ИИ промахнулся в $row:$col');
    }
    print(
      'ИИ стреляет в ${String.fromCharCode('A'.codeUnitAt(0) + col)}${row + 1}: ${hit ? 'Попадание!' : 'Промах!'}',
    );
    return hit;
  }
}

class Game {
  Player player1;
  Player? player2;
  GameMode mode;
  int player1Wins = 0;
  int player2Wins = 0;
  int gamesPlayed = 0;

  final StreamController<String> _gameEventController =
      StreamController<String>.broadcast();
  Stream<String> get gameEvents => _gameEventController.stream;

  Game(this.mode) : player1 = HumanPlayer('Игрок 1') {
    if (mode == GameMode.playerVsAI) {
      player2 = AIPlayer();
    } else {
      player2 = HumanPlayer('Игрок 2');
    }

    player1.events.listen((event) {
      _gameEventController.add('${player1.name}: $event');
    });

    player2!.events.listen((event) {
      _gameEventController.add('${player2!.name}: $event');
    });
  }

  Future<void> play() async {
    player1.stats = PlayerStats(player1.name);
    player2!.stats = PlayerStats(player2!.name);

    print('Подготовка игровых полей...');
    await _prepareBoards();

    Player attacker = player1;
    Player defender = player2!;

    while (true) {
      bool success = await attacker.makeMove(defender);

      if (player1.ownBoard.isDefeated() || player2!.ownBoard.isDefeated()) {
        break;
      }

      if (!success) {
        final temp = attacker;
        attacker = defender;
        defender = temp;
        print('Ход переходит ${attacker.name}');
        await Future.delayed(Duration(milliseconds: 580));
      }
    }

    player1.stats.shipsRemaining = player1.ownBoard.shipsLeft;
    player2!.stats.shipsRemaining = player2!.ownBoard.shipsLeft;

    final winner = player1.ownBoard.isDefeated() ? player2! : player1;
    final loser = player1.ownBoard.isDefeated() ? player1 : player2!;

    print('${winner.name} одержал победу!');

    if (winner == player1) {
      player1Wins++;
    } else {
      player2Wins++;
    }

    gamesPlayed++;

    displayScore();
    displayStats();
    await saveStatsToFileAsync();
  }

  Future<void> _prepareBoards() async {
    player1.placeShips();
    if (player2 is AIPlayer) {
      player2!.ownBoard = await Board.createBoardAsync();
      player2!.ownBoard.display(true, title: 'Поле противника (для отладки)');
    } else {
      player2!.placeShips();
    }
  }

  void displayScore() {
    print('=== Общий счёт ===');
    print('Сыграно партий: $gamesPlayed');
    print('Победы ${player1.name}: $player1Wins');
    print('Победы ${player2!.name}: $player2Wins');
    print('');
  }

  void displayStats() {
    print('=== Итоговая статистика ===');
    print(player1.stats);
    print(player2!.stats);
  }

  Future<void> saveStatsToFileAsync() async {
    try {
      final statsDir = Directory('game_stats');
      if (!statsDir.existsSync()) {
        await statsDir.create();
      }

      final now = DateTime.now();
      final fileName =
          'stats_${now.year}-${now.month}-${now.day}_${now.hour}-${now.minute}-${now.second}.txt';
      final file = File('game_stats/$fileName');

      final content =
          '''
МОРСКОЙ БОЙ - СТАТИСТИКА
Дата: ${now.toString()}
Режим: ${mode == GameMode.playerVsAI ? 'Игрок vs ИИ' : 'Игрок vs Игрок'}

${player1.stats}

${player2!.stats}

=== ОБЩИЙ СЧЁТ ===
Сыграно: $gamesPlayed
${player1.name}: $player1Wins
${player2!.name}: $player2Wins
''';

      await file.writeAsString(content);
      print('Результат сохранён → game_stats/$fileName');
    } catch (e) {
      print('Ошибка сохранения: $e');
    }
  }

  Future<bool> replay() async {
    print('Ещё партию? (д/н)');
    String choice = await _asyncReadLine();
    return choice.toLowerCase() == 'д';
  }

  Future<String> _asyncReadLine() {
    return Future.delayed(Duration.zero, () => stdin.readLineSync()!.trim());
  }

  void dispose() {
    player1.dispose();
    player2!.dispose();
    _gameEventController.close();
  }
}

void main() async {
  print('Добро пожаловать в Морской бой!');
  print('Выберите режим игры:');
  print('1 → против компьютера');
  print('2 → два игрока');

  String modeInput = await _asyncReadLine();
  GameMode mode = modeInput == '1'
      ? GameMode.playerVsAI
      : GameMode.playerVsPlayer;

  try {
    final game = Game(mode);

    game.gameEvents.listen((event) {});

    bool keepPlaying = true;
    while (keepPlaying) {
      await game.play();
      keepPlaying = await game.replay();
    }

    game.dispose();
  } catch (e) {
    print('Ошибка: $e');
  }
}

Future<String> _asyncReadLine() {
  return Future.delayed(Duration.zero, () => stdin.readLineSync()!.trim());
}
