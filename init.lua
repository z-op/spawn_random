-- Mod: Random Spawn (spawn_random)
-- Версия: 3.3 для Minetest 5.0+
-- Лицензия: MIT

local mod_storage = minetest.get_mod_storage()
local S = minetest.get_translator("spawn_random")

-- Конфигурация по умолчанию
local DEFAULT_CONFIG = {
    radius = 2000,  -- Уменьшим радиус для повышения успешности
    max_attempts = 200,  -- Увеличим попытки
    use_beds = true,
    use_static_spawnpoint_as_center = true,
    welcome_message = S("Добро пожаловать! Вы появились в случайном месте."),
    min_height = -100,
    max_height = 1000,
    use_spiral_search = true,
    allow_water_spawn = true,  -- Разрешим спавн в воде как временную меру
    fallback_to_static = true,
    give_starter_kit = true,
    max_spawn_height = 200,
    -- Новые параметры
    use_map_seed = false,  -- Использовать seed мира для предсказуемого спавна
    min_distance_from_center = 50,  -- Минимальное расстояние от центра
    search_step = 10,  -- Шаг при поиске поверхности
}

-- Текущая конфигурация
local CONFIG = table.copy(DEFAULT_CONFIG)

-- Центральная точка (динамическая)
local center_pos = {x = 0, y = 0, z = 0}

-- ============================================
-- ВСПОМОГАТЕЛЬНЫЕ ФУНКЦИИ
-- ============================================

-- Сохранение центра в ModStorage
local function save_center()
    mod_storage:set_string("center_pos", minetest.serialize(center_pos))
end

-- Сохранение конфигурации в ModStorage
local function save_config()
    mod_storage:set_string("config", minetest.serialize(CONFIG))
end

-- Загрузка конфигурации из ModStorage
local function load_config()
    local saved = minetest.deserialize(mod_storage:get_string("config"))
    if saved and type(saved) == "table" then
        for key, value in pairs(saved) do
            CONFIG[key] = value
        end
        minetest.log("action", "[spawn_random] Config loaded from ModStorage")
    end
end

-- Инициализация центра спавна
local function init_spawn_center()
    -- Загружаем сохраненный центр из ModStorage
    local saved_center = minetest.deserialize(mod_storage:get_string("center_pos"))
    if saved_center and type(saved_center) == "table" then
        center_pos = saved_center
        minetest.log("action", "[spawn_random] Loaded saved center: " ..
            minetest.pos_to_string(center_pos))
        return
    end

    -- Пробуем использовать static_spawnpoint
    if CONFIG.use_static_spawnpoint_as_center then
        local static_spawn = minetest.settings:get_pos("static_spawnpoint")
        if static_spawn then
            center_pos = static_spawn
            minetest.log("action", "[spawn_random] Using static_spawnpoint as center")
            save_center()
            return
        end
    end

    -- Используем точку по умолчанию
    center_pos = {x = 0, y = 0, z = 0}
    minetest.log("action", "[spawn_random] Using default center (0,0,0)")
end

-- Улучшенная проверка безопасности позиции
local function is_position_safe(pos, allow_water)
    -- Проверяем, что позиция в разумных пределах
    if pos.y < CONFIG.min_height or pos.y > CONFIG.max_spawn_height then
        return false
    end

    local node_feet = minetest.get_node(pos)
    local node_head = minetest.get_node({x = pos.x, y = pos.y + 1, z = pos.z})
    local node_legs = minetest.get_node({x = pos.x, y = pos.y - 1, z = pos.z})

    -- Пропускаем "ignore" блоки - карта не сгенерирована
    if node_feet.name == "ignore" or node_head.name == "ignore" or node_legs.name == "ignore" then
        return false
    end

    -- Получаем определения нод
    local def_feet = minetest.registered_nodes[node_feet.name]
    local def_head = minetest.registered_nodes[node_head.name]
    local def_legs = minetest.registered_nodes[node_legs.name]

    if not def_feet or not def_head or not def_legs then
        return false
    end

    -- Ноги должны быть в воздухе
    if def_feet.walkable then
        return false
    end

    -- Над головой должен быть воздух
    if def_head.walkable then
        return false
    end

    -- Под ногами должна быть твердая поверхность
    if not def_legs.walkable then
        return false
    end

    -- Проверка на жидкости (если запрещено)
    local check_water = allow_water or CONFIG.allow_water_spawn
    if not check_water then
        local liquid_groups = {"water", "liquid"}
        for _, group in ipairs(liquid_groups) do
            if minetest.get_item_group(node_feet.name, group) > 0 or
               minetest.get_item_group(node_head.name, group) > 0 or
               minetest.get_item_group(node_legs.name, group) > 0 then
                return false
            end
        end
    end

    -- Проверка на опасные блоки
    local dangerous_groups = {"lava", "fire"}
    for _, group in ipairs(dangerous_groups) do
        if minetest.get_item_group(node_feet.name, group) > 0 or
           minetest.get_item_group(node_head.name, group) > 0 or
           minetest.get_item_group(node_legs.name, group) > 0 then
            return false
        end
    end

    return true
end

-- Упрощенный поиск поверхности (более устойчивый)
local function find_surface_level(x, z)
    -- Пробуем несколько подходов к поиску поверхности

    -- Способ 1: Используем встроенную функцию
    if minetest.get_spawn_level then
        local y = minetest.get_spawn_level(x, z)
        if y and y >= CONFIG.min_height and y <= CONFIG.max_spawn_height then
            return y
        end
    end

    -- Способ 2: Ищем с высоты 50 вниз
    for y = 50, CONFIG.min_height, -CONFIG.search_step do
        local node = minetest.get_node({x = x, y = y, z = z})
        local node_below = minetest.get_node({x = x, y = y - 1, z = z})

        if node.name == "ignore" or node_below.name == "ignore" then
            -- Если встречаем ignore, пробуем другую высоту
            break
        end

        local def = minetest.registered_nodes[node.name]
        local def_below = minetest.registered_nodes[node_below.name]

        if def and def_below then
            if not def.walkable and def_below.walkable then
                return y
            end
        end
    end

    -- Способ 3: Пробуем поиск с разных высот
    for start_y = 200, 20, -20 do
        for y = start_y, math.max(start_y - 50, CONFIG.min_height), -1 do
            local node = minetest.get_node({x = x, y = y, z = z})
            local node_below = minetest.get_node({x = x, y = y - 1, z = z})

            if node.name ~= "ignore" and node_below.name ~= "ignore" then
                local def = minetest.registered_nodes[node.name]
                local def_below = minetest.registered_nodes[node_below.name]

                if def and def_below and not def.walkable and def_below.walkable then
                    return y
                end
            end
        end
    end

    -- Если ничего не нашли, возвращаем nil
    return nil
end

-- Альтернативный способ: найти ЛЮБУЮ поверхность (даже в воде)
local function find_any_surface(x, z)
    -- Ищем просто любой переход воздух-земля
    for y = 50, CONFIG.min_height, -1 do
        local node = minetest.get_node({x = x, y = y, z = z})
        local node_below = minetest.get_node({x = x, y = y - 1, z = z})

        if node.name ~= "ignore" and node_below.name ~= "ignore" then
            local def = minetest.registered_nodes[node.name]
            local def_below = minetest.registered_nodes[node_below.name]

            if def and def_below and not def.walkable and def_below.walkable then
                return y
            end
        end
    end
    return nil
end

-- Спиральный поиск с более разумными параметрами
local function spiral_search(callback)
    local r = math.min(CONFIG.radius, 100)
    local step = math.max(5, math.floor(r / 20))  -- Адаптивный шаг

    local x, z, dx, dz = 0, 0, 0, -step

    for i = 1, (r * 2 / step + 1) ^ 2 do
        if (-r <= x) and (x <= r) and (-r <= z) and (z <= r) then
            local test_x = center_pos.x + x
            local test_z = center_pos.z + z

            -- Пропускаем точки слишком близко к центру
            local dist = math.sqrt(x*x + z*z)
            if dist >= CONFIG.min_distance_from_center then
                local result = callback(test_x, test_z)
                if result then
                    return result
                end
            end
        end

        if (x == z) or (x < 0 and x == -z) or (x > 0 and x == 1 - z) then
            dx, dz = -dz, dx
        end

        x = x + dx
        z = z + dz
    end

    return nil
end

-- Основной поиск позиции с улучшенной логикой
local function find_random_spawn_position(player_name)
    if not center_pos or not center_pos.x then
        minetest.log("error", "[spawn_random] No valid spawn center defined!")
        return {x = 0, y = 10, z = 0}
    end

    local start_time = minetest.get_us_time()

    -- Попытка 1: Случайный поиск с постепенным увеличением радиуса
    for radius_mult = 1, 3 do
        local current_radius = math.min(CONFIG.radius * radius_mult / 3, 300)

        for attempt = 1, math.floor(CONFIG.max_attempts / 3) do
            local angle = math.random() * 2 * math.pi
            local distance = math.sqrt(math.random()) * current_radius

            -- Гарантируем минимальное расстояние от центра
            distance = math.max(distance, CONFIG.min_distance_from_center)

            local x = math.floor(center_pos.x + math.cos(angle) * distance)
            local z = math.floor(center_pos.z + math.sin(angle) * distance)

            -- Пробуем найти поверхность
            local y = find_surface_level(x, z)
            if not y then
                y = find_any_surface(x, z)
            end

            if y then
                local pos = {x = x, y = y, z = z}

                -- Пробуем с разными уровнями допусков
                local tolerances = {true, CONFIG.allow_water_spawn}
                for _, water_allowed in ipairs(tolerances) do
                    if is_position_safe(pos, water_allowed) then
                        local elapsed = (minetest.get_us_time() - start_time) / 1000000
                        minetest.log("action", string.format(
                            "[spawn_random] Found position for %s at %s (radius: %.0f, attempts: %d, time: %.2fs)",
                            player_name, minetest.pos_to_string(pos), current_radius, attempt, elapsed
                        ))
                        return pos
                    end
                end
            end

            -- Если не нашли, пробуем смещенную точку
            if attempt % 10 == 0 then
                x = x + math.random(-5, 5)
                z = z + math.random(-5, 5)
                y = find_surface_level(x, z)

                if y then
                    local pos = {x = x, y = y, z = z}
                    if is_position_safe(pos, true) then  -- Разрешаем воду
                        local elapsed = (minetest.get_us_time() - start_time) / 1000000
                        minetest.log("action", string.format(
                            "[spawn_random] Found fallback position for %s at %s (time: %.2fs)",
                            player_name, minetest.pos_to_string(pos), elapsed
                        ))
                        return pos
                    end
                end
            end
        end
    end

    -- Попытка 2: Спиральный поиск
    if CONFIG.use_spiral_search then
        minetest.log("action", "[spawn_random] Random search failed, trying spiral search")

        local found = spiral_search(function(x, z)
            local y = find_surface_level(x, z)
            if not y then
                y = find_any_surface(x, z)
            end

            if y then
                local pos = {x = x, y = y, z = z}
                if is_position_safe(pos, true) then  -- Разрешаем воду
                    return pos
                end
            end
            return nil
        end)

        if found then
            return found
        end
    end

    -- Попытка 3: Проверяем несколько точек вокруг центра
    local offsets = {
        {x = 20, z = 0}, {x = -20, z = 0}, {x = 0, z = 20}, {x = 0, z = -20},
        {x = 30, z = 30}, {x = -30, z = 30}, {x = 30, z = -30}, {x = -30, z = -30}
    }

    for _, offset in ipairs(offsets) do
        local x = center_pos.x + offset.x
        local z = center_pos.z + offset.z
        local y = find_surface_level(x, z)

        if y then
            local pos = {x = x, y = y, z = z}
            if is_position_safe(pos, true) then
                minetest.log("action", "[spawn_random] Found position near center")
                return pos
            end
        end
    end

    -- Попытка 4: Используем static_spawnpoint
    if CONFIG.fallback_to_static then
        local static_spawn = minetest.settings:get_pos("static_spawnpoint")
        if static_spawn then
            minetest.log("warning", "[spawn_random] Falling back to static_spawnpoint")

            -- Проверяем, безопасен ли static_spawnpoint
            local pos = {x = static_spawn.x, y = static_spawn.y + 1, z = static_spawn.z}
            if is_position_safe(pos, true) then
                return pos
            else
                -- Если не безопасен, ищем поверхность рядом
                for dx = -5, 5 do
                    for dz = -5, 5 do
                        local x = static_spawn.x + dx * 3
                        local z = static_spawn.z + dz * 3
                        local y = find_any_surface(x, z)

                        if y then
                            local pos = {x = x, y = y, z = z}
                            if is_position_safe(pos, true) then
                                return pos
                            end
                        end
                    end
                end

                -- В крайнем случае возвращаем static_spawnpoint
                return pos
            end
        end
    end

    -- Последний вариант: над центром
    minetest.log("error", "[spawn_random] Could not find any spawn position!")
    return {x = center_pos.x, y = center_pos.y + 10, z = center_pos.z}
end

-- ============================================
-- ОБРАБОТЧИКИ СОБЫТИЙ
-- ============================================

-- Функция для безопасного спавна игрока
local function safe_player_spawn(player, spawn_pos)
    if not player or not player:is_player() then
        return
    end

    local name = player:get_player_name()

    -- Устанавливаем позицию
    player:set_pos(spawn_pos)

    -- Отправляем сообщение
    if CONFIG.welcome_message ~= "" then
        minetest.chat_send_player(name, CONFIG.welcome_message)
    end

    -- Даем стартовый набор
    if CONFIG.give_starter_kit then
        local inv = player:get_inventory()
        if inv then
            if not inv:contains_item("main", "default:pick_steel") then
                inv:add_item("main", "default:pick_steel")
            end
            inv:add_item("main", "default:torch 8")
            inv:add_item("main", "default:apple 3")
        end
    end

    minetest.log("action", string.format(
        "[spawn_random] Player %s spawned at %s",
        name, minetest.pos_to_string(spawn_pos)
    ))
end

-- Обработчик нового игрока
minetest.register_on_newplayer(function(player)
    if not player or not player:is_player() then
        return
    end

    local name = player:get_player_name()
    local spawn_pos = find_random_spawn_position(name)

    -- Используем безопасный спавн
    safe_player_spawn(player, spawn_pos)
end)

-- Обработчик возрождения
minetest.register_on_respawnplayer(function(player)
    if not player or not player:is_player() then
        return false
    end

    local name = player:get_player_name()

    -- Проверяем кровать
    if CONFIG.use_beds then
        local meta = player:get_meta()
        if meta:get_string("spawn") ~= "" then
            return false
        end
    end

    -- Используем случайный спавн
    local spawn_pos = find_random_spawn_position(name)

    -- Небольшая задержка перед возрождением
    minetest.after(0.1, function()
        local p = minetest.get_player_by_name(name)
        if p then
            p:set_pos(spawn_pos)
            minetest.chat_send_player(name, S("Вы возродились в случайном месте."))

            minetest.log("action", string.format(
                "[spawn_random] Player %s respawned at %s",
                name, minetest.pos_to_string(spawn_pos)
            ))
        end
    end)

    return true
end)

-- ============================================
-- API ДЛЯ ДРУГИХ МОДОВ
-- ============================================

spawn_random = {
    get_center = function()
        return table.copy(center_pos)
    end,

    set_center = function(pos)
        if pos and type(pos) == "table" and pos.x and pos.y and pos.z then
            center_pos = {x = pos.x, y = pos.y, z = pos.z}
            save_center()
            return true
        end
        return false
    end,

    get_radius = function()
        return CONFIG.radius
    end,

    set_radius = function(radius)
        if type(radius) == "number" and radius > 0 then
            CONFIG.radius = radius
            save_config()
            return true
        end
        return false
    end,

    find_spawn_position = function(player_name)
        return find_random_spawn_position(player_name)
    end,

    get_config = function()
        return table.copy(CONFIG)
    end,

    set_config = function(key, value)
        if CONFIG[key] ~= nil then
            CONFIG[key] = value
            save_config()
            return true
        end
        return false
    end
}

-- ============================================
-- ЧАТ-КОМАНДЫ
-- ============================================

minetest.register_chatcommand("randomspawn", {
    description = S("Телепортироваться в случайную точку спавна"),
    func = function(name)
        local player = minetest.get_player_by_name(name)
        if not player then
            return false, S("Игрок не найден")
        end

        local pos = spawn_random.find_spawn_position(name)
        player:set_pos(pos)

        local dist = math.sqrt(
            (pos.x - center_pos.x)^2 +
            (pos.z - center_pos.z)^2
        )

        return true, S("Вы телепортированы в: @1 (расстояние от центра: @2 блоков)",
            minetest.pos_to_string(pos), math.floor(dist))
    end
})

minetest.register_chatcommand("setspawncenter", {
    description = S("Установить центр спавна в текущую позицию"),
    privs = {server = true},
    func = function(name)
        local player = minetest.get_player_by_name(name)
        if not player then
            return false, S("Игрок не найден")
        end

        local pos = player:get_pos()
        local new_center = {
            x = math.floor(pos.x + 0.5),
            y = math.floor(pos.y + 0.5),
            z = math.floor(pos.z + 0.5)
        }

        if spawn_random.set_center(new_center) then
            return true, S("Центр спавна установлен: @1",
                minetest.pos_to_string(new_center))
        end

        return false, S("Ошибка установки центра")
    end
})

minetest.register_chatcommand("setspawnradius", {
    description = S("Установить радиус спавна"),
    privs = {server = true},
    func = function(name, param)
        local radius = tonumber(param)
        if not radius or radius < 10 then
            return false, S("Использование: /setspawnradius <радиус> (мин. 10)")
        end

        if spawn_random.set_radius(radius) then
            return true, S("Радиус спавна установлен: @1 блоков", radius)
        end

        return false, S("Ошибка установки радиуса")
    end
})

minetest.register_chatcommand("spawninfo", {
    description = S("Информация о настройках спавна"),
    func = function(name)
        local player = minetest.get_player_by_name(name)
        if not player then
            return false, S("Игрок не найден")
        end

        local pos = player:get_pos()
        local dist = math.sqrt(
            (pos.x - center_pos.x)^2 +
            (pos.z - center_pos.z)^2
        )

        local static_spawn = minetest.settings:get_pos("static_spawnpoint")
        local static_info = ""
        if static_spawn then
            static_info = S("\nstatic_spawnpoint: @1", minetest.pos_to_string(static_spawn))
        end

        local info = {
            "=== " .. S("Настройки спавна") .. " ===",
            S("Центр: @1", minetest.pos_to_string(center_pos)),
            S("Радиус: @1 блоков", CONFIG.radius),
            S("Минимальное расстояние от центра: @1 блоков", CONFIG.min_distance_from_center),
            S("Ваше расстояние до центра: @1 блоков", math.floor(dist)),
            S("Макс. попыток поиска: @1", CONFIG.max_attempts),
            S("Макс. высота спавна: @1", CONFIG.max_spawn_height),
            S("Спавн в воде: @1", CONFIG.allow_water_spawn and S("разрешён") or S("запрещён")),
            S("Использовать кровати: @1", CONFIG.use_beds and S("да") or S("нет")),
            S("Раздавать стартовый набор: @1", CONFIG.give_starter_kit and S("да") or S("нет")) ..
            static_info,
            "======================"
        }

        return true, table.concat(info, "\n")
    end
})

minetest.register_chatcommand("respawnconfig", {
    description = S("Сбросить настройки спавна к умолчанию"),
    privs = {server = true},
    func = function(name)
        CONFIG = table.copy(DEFAULT_CONFIG)
        mod_storage:set_string("config", "")
        save_config()
        return true, S("Настройки сброшены к умолчанию")
    end
})

-- Новая команда для тестирования поиска позиции
minetest.register_chatcommand("testspawn", {
    description = S("Протестировать поиск позиции для спавна"),
    privs = {server = true},
    func = function(name, param)
        local player = minetest.get_player_by_name(name)
        if not player then
            return false, S("Игрок не найден")
        end

        local test_name = param or name
        local start_time = minetest.get_us_time()
        local pos = spawn_random.find_spawn_position(test_name)
        local elapsed = (minetest.get_us_time() - start_time) / 1000000

        local result = {
            S("Результат теста для @1:", test_name),
            S("Позиция: @1", minetest.pos_to_string(pos)),
            S("Время поиска: @1 секунд", string.format("%.3f", elapsed)),
            S("Расстояние от центра: @1 блоков",
              math.floor(math.sqrt((pos.x - center_pos.x)^2 + (pos.z - center_pos.z)^2)))
        }

        return true, table.concat(result, "\n")
    end
})

-- ============================================
-- ИНИЦИАЛИЗАЦИЯ МОДА
-- ============================================

-- Загрузка при старте сервера
minetest.register_on_mods_loaded(function()
    load_config()
    init_spawn_center()

    minetest.log("action", "[spawn_random] Мод загружен!")
    minetest.log("action", string.format(
        "[spawn_random] Центр: %s, Радиус: %d блоков",
        minetest.pos_to_string(center_pos), CONFIG.radius
    ))

    -- Сохраняем текущую конфигурацию
    save_config()
end)

-- Автосохранение при выгрузке мода
minetest.register_on_shutdown(function()
    save_center()
    save_config()
    minetest.log("action", "[spawn_random] Настройки сохранены")
end)
