# Random Spawn Mod v3.0

Мод для случайного спавна игроков в радиусе от заданной точки.

## Особенности v3.0
- Для Minetest 5.0+
- Использует ModStorage для сохранения данных
- Автоматически использует `static_spawnpoint` как центр
- API для других модов
- Полностью настраиваемый

## Команды
- `/randomspawn` - телепортироваться в случайную точку спавна
- `/setspawncenter` - установить центр спавна (server)
- `/setspawnradius <радиус>` - установить радиус (server, мин. 10)
- `/spawninfo` - информация о текущих настройках
- `/resetspawncenter` - сбросить центр к static_spawnpoint (server)
- `/respawnconfig` - сбросить настройки к умолчанию (server)

## Конфигурация в minetest.conf
```ini
static_spawnpoint = 100,50,200  # Центр спавна

##API
local center = spawn_random.get_center()
local radius = spawn_random.get_radius()
spawn_random.set_center({x=100, y=50, z=200})
spawn_random.set_radius(1000)
local pos = spawn_random.find_spawn_position("player_name")
