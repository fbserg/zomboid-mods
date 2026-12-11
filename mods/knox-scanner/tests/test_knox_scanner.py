"""Portable boundaries for the event feed. No native game check has run yet."""
from pathlib import Path
import json
import unittest
from lupa.lua51 import LuaRuntime

LUA = Path(__file__).resolve().parents[1] / "KnoxScanner/42/media/lua"
FIXTURE = r'''
SandboxVars = {KnoxScanner={ServerJournal=false}}
written = {}
function getFileWriter(name, create, append)
    lastFile = name
    assert(create and append)
    if not name:match("%.txt$") then return nil end -- the real game refuses other extensions
    return {write=function(_, text) written[#written+1] = text end, close=function() end}
end
opts = {}
local function option(id, value)
    opts[id] = value
    return {getValue=function() return opts[id] end}
end
PZAPI = {ModOptions={create=function(_, id, name)
    local made = {}
    return {addDescription=function() end,
        addTickBox=function(_, id, name, value) made[id] = option(id, value); return made[id] end,
        addKeyBind=function(_, id, name, key) made[id] = option(id, key); return made[id] end,
        getOption=function(_, id) return made[id] end}
end}}
handlers = {}
notes = {}
scans = 0
function getText(key, arg) return arg and key .. ":" .. arg or key end
HaloTextHelper = {addText=function(player, text) notes[#notes+1] = text end}
package.preload["KnoxScanner"] = function() end
Events = setmetatable({}, {__index=function(t, k)
    local listeners = {}
    local e = {Add=function(fn) listeners[#listeners+1] = fn end, Remove=function(fn)
        for i,listener in ipairs(listeners) do if listener == fn then table.remove(listeners,i);break end end end}
    handlers[k] = function(...)
        local snapshot = {unpack(listeners)}
        for _,fn in ipairs(snapshot) do fn(...) end
    end
    rawset(t, k, e); return e
end})
clock = {minute=0, age=24*11+14, hour=14, nights=11, heliDay=-1, heliStart=9, heliEnd=19}
function getGameTime() return {
    getWorldAgeHours=function() return clock.age end, getHour=function() return clock.hour end, getMinutes=function() return clock.minute end,
    getTimeOfDay=function() return clock.hour end, getNightsSurvived=function() return clock.nights end,
    getHelicopterDay1=function() return clock.heliDay end,
    getHelicopterStartHour=function() return clock.heliStart end, getHelicopterEndHour=function() return clock.heliEnd end} end
power = true
zones = {size=function() return mapZone and 1 or 0 end,get=function() return {getType=function() return mapZone end} end}
ISInventoryTransferAction={start=function(a) end,perform=function(a) return "vanilla" end}
ISStartVehicleEngine={perform=function() return "vanilla" end}
ISGrabItemAction={start=function(a) end,perform=ISInventoryTransferAction.perform}
AnimalContextMenu={doAnimalBodyMenu=function() return "vanilla" end}
ISToggleHutchDoor={start=function() end,perform=function() end}
function getWorld() return {getMetaGrid=function() return {getZonesAt=function() return zones end} end,isHydroPowerOn=function() return power end} end
zombies = {}
function getCell() return {getZombieList=function()
    scans = scans + 1
    return {size=function() return #zombies end, get=function(_, i) return zombies[i+1] end} end} end
function zombieAt(x, y) return {getX=function() return x end, getY=function() return y end} end
me = {x=9000, y=9000, dead=false, room=nil, bites=0, health=100, kills=0, hours=24*11, localPlayer=true}
function me:getDistanceSq(other) return (other:getX() - self.x) ^ 2 + (other:getY() - self.y) ^ 2 end
function me:getX() return self.x end
function me:getY() return self.y end
function me:getFullName() return 'Audrey Cook' end
function me:getVehicle() return self.vehicle end
function me:getPrimaryHandItem() return self.held end
ISVehicleMenu = {getVehicleDisplayName=function(v) return v.label end}
function me:isDead() return self.dead end
function me:isLocalPlayer() return self.localPlayer end
function me:getZombieKills() return self.kills end
function me:getHoursSurvived() return self.hours end
function me:getCurrentSquare() return {getRoom=function() return me.room and {getName=function() return me.room end} end} end
function me:getBodyDamage() return {getNumPartsBitten=function() return me.bites end,
    getOverallBodyHealth=function() return me.health end} end
function isClient() return true end
function me:getWornItems() return {size=function() return 0 end} end
function getSpecificPlayer(i) return i == 0 and me or nil end
'''


class Scanner(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime()
        self.lua.execute(FIXTURE)
        self.lua.execute((LUA / "shared/KnoxScanner.lua").read_text())
        self.lua.execute((LUA / "client/KnoxScannerClient.lua").read_text())
        self.lua.execute((LUA / "client/KnoxScannerTravel.lua").read_text())
        self.g = self.lua.globals()

    def poll(self):
        self.g.handlers.EveryOneMinute()

    def lines(self):
        return [json.loads(line)["content"] for line in self.g.written.values()]

    def test_host_builds_rows_from_sender_and_discards_untrusted_fields(self):
        self.lua.execute("function isServer() return true end; SandboxVars.KnoxScanner.ServerJournal=true")
        self.lua.execute((LUA / "server/KnoxScannerServer.lua").read_text())
        self.lua.execute("""
            function sendClientCommand(p, module, command, args)
                assert(not args.character and not args.content)
                args.named = false
                args.character, args.username, args.content = 'Impostor', 'Fake', '@everyone'
                args.file, args.day, args.place = 'Other.txt', 500, 'Invented'
                handlers.OnClientCommand(module, command, p, args)
            end
            opts.names=true
            KnoxScanner.emit('trip','A survivor rode in "Van".',43)
            KnoxScanner.emit('storm','A blizzard is rolling in.')
            for id in pairs(opts) do opts[id] = false end
            KnoxScanner.emit('trip','A survivor left the van.',43)
            KnoxScanner.poll()
            me.kills = 100
            KnoxScanner.poll()
            """)
        named, world, disembarked, milestone = [json.loads(line) for line in self.g.written.values()]
        self.assertEqual(self.g.lastFile, 'KnoxScannerServer.txt')
        self.assertEqual(named["username"], 'Knox Scanner')
        self.assertEqual((named["day"], named["place"]), (12, 'the countryside'))
        self.assertEqual((named["character"], named["vehicle_id"]), ('Audrey Cook', 43))
        self.assertEqual(named["text"], 'Audrey Cook rode in "Van".')
        self.assertEqual(named["allowed_mentions"], {"parse": []})
        self.assertNotIn('character', world)
        self.assertEqual((disembarked['character'], disembarked['vehicle_id']), ('Audrey Cook', 43))
        self.assertEqual((milestone['kind'], milestone['character']), ('kills', 'Audrey Cook'))
        self.assertEqual(len(self.g.notes), 2)
        self.lua.execute("""
            local function report(args) handlers.OnClientCommand('KnoxScanner','report',me,args) end
            report({kind='enabled',text='a',named=false})
            report({kind='invented',text='a',named=true})
            report({kind='loot',text={},named=true})
            report({kind='trip',text='x',vehicle='bad',named=true})
            report({kind='loot',text=string.rep('x',1601),named=true})
            SandboxVars.KnoxScanner.ServerJournal=false
            report({kind='trip',text='a',named=false})
            """)
        self.assertEqual(len(self.g.written), 4)

    def test_host_keeps_unicode_custom_labels_inert_and_shortens_long_reports(self):
        self.lua.execute("function isServer() return true end; SandboxVars.KnoxScanner.ServerJournal=true")
        self.lua.execute((LUA / "server/KnoxScannerServer.lua").read_text())
        self.lua.execute("function sendClientCommand(p,m,c,a) handlers.OnClientCommand(m,c,p,a) end")
        label = 'Café 🧟 "北門" @everyone <@123456789012345678>'
        event = f'A survivor picked up 1 x "{label}".'
        self.g.KnoxScanner.emit("loot", event)
        self.g.KnoxScanner.emit("label", 'A survivor renamed "Bag" to "' + '🧟' * 500 + '".')
        item, long_name = [json.loads(line) for line in self.g.written.values()]
        self.assertEqual(item["text"], event.replace("A survivor", "Audrey Cook"))
        self.assertEqual(item["allowed_mentions"], {"parse": []})
        self.assertEqual(item["character"], "Audrey Cook")
        self.assertEqual(long_name["kind"], "label")
        self.assertEqual(long_name["text"], 'Audrey Cook renamed "Bag" to...')

    def test_single_player_uses_local_journal_with_default_host_setting(self):
        self.lua.execute("function isClient() return false end; SandboxVars.KnoxScanner.ServerJournal=true")
        self.g.KnoxScanner.emit("request", "A survivor is asking for a broadcast.")
        self.assertEqual(self.g.lastFile, 'KnoxScanner.txt')

    def test_first_poll_reports_nothing(self):
        self.g.me.x, self.g.me.y, self.g.me.bites = 10800, 9900, 1
        self.poll()
        self.assertEqual(self.lines(), [])

    def test_town_arrival_is_one_discord_ready_line(self):
        self.poll()
        self.g.me.x, self.g.me.y = 10800, 9900
        self.poll()
        self.poll()
        raw = list(self.g.written.values())
        self.assertEqual(len(raw), 1)
        self.assertTrue(raw[0].endswith("\n") and raw[0].isascii())
        self.assertEqual(json.loads(raw[0]), {"username": "Knox Scanner",
            "content": "\U0001F4E1 town | Muldraugh | day 12, 14:00 | A survivor reached Muldraugh.",
            "kind": "town", "place": "Muldraugh", "day": 12, "hour": 14, "minute": 0, "allowed_mentions": {"parse": []}, "text": "A survivor reached Muldraugh."})
        self.assertEqual(list(self.g.notes.values()), ["IGUI_KnoxScanner_sent:town"])

    def test_leaving_and_returning_to_the_same_town_is_silent(self):
        self.poll()
        for x in (10800, 9000, 10800):
            self.g.me.x, self.g.me.y = x, 9900
            self.poll()
        self.assertEqual(len(self.lines()), 1)

    def test_a_toggle_and_the_master_switch_silence_events(self):
        self.poll()
        self.g.opts.bitten = False
        self.g.me.bites = 1
        self.poll()
        self.g.opts.enabled = False
        self.g.power = False
        self.poll()
        self.assertEqual(self.lines(), [])

    def test_bite_injury_kills_power_and_landmark(self):
        self.poll()
        me = self.g.me
        me.bites, me.health, me.kills, me.room = 1, 40, 205, "policestorage"
        self.g.power = False
        self.poll()
        self.poll()
        kinds = [line.split(" | ")[0].split(" ")[1] for line in self.lines()]
        self.assertEqual(kinds, ["landmark", "bitten", "hurt", "kills", "power"])
        self.assertIn("killed 200 zombies", self.lines()[3])
        self.assertTrue(all(" | the countryside | " in line for line in self.lines()))

    def test_injury_needs_recovery_before_it_reports_again(self):
        self.poll()
        for health in (40, 60, 40, 80, 40):
            self.g.me.health = health
            self.poll()
        self.assertEqual([line.split()[1] for line in self.lines()], ["hurt", "recovery", "hurt"])

    def test_helicopter_reports_once_inside_its_window(self):
        self.poll()
        self.g.clock.heliDay = 11
        self.poll()
        self.poll()
        self.g.clock.hour = 20
        self.poll()
        self.assertEqual(len(self.lines()), 1)
        self.assertIn("helicopter", self.lines()[0])

    def test_horde_counts_nearby_zombies_and_cools_down(self):
        self.poll()
        self.lua.execute("for i = 1, 39 do zombies[i] = zombieAt(9005, 9005) end zombies[40] = zombieAt(9100, 9000)")
        self.poll()
        self.assertEqual(self.lines(), [])
        self.lua.execute("zombies[40] = zombieAt(9012, 8984)")
        self.poll()
        self.poll()
        self.assertEqual(len(self.lines()), 1)
        self.g.clock.age += 6
        self.poll()
        self.assertEqual(len(self.lines()), 2)

    def test_death_reports_the_local_player_only_and_resets_the_baseline(self):
        self.poll()
        self.g.me.localPlayer = False
        self.g.handlers.OnPlayerDeath(self.g.me)
        self.assertEqual(self.lines(), [])
        self.g.me.localPlayer, self.g.me.kills = True, 37
        self.g.handlers.OnPlayerDeath(self.g.me)
        self.assertIn("died after 11 days and 37 zombie kills", self.lines()[0])
        self.g.me.x, self.g.me.y = 10800, 9900
        self.poll()
        self.assertEqual(len(self.lines()), 1)

    def test_note_toggle_and_option_labels(self):
        self.poll()
        self.g.opts.note = False
        self.g.me.bites = 1
        self.poll()
        self.assertEqual(len(self.lines()), 1)
        self.assertEqual(len(self.g.notes), 0)
        translations = json.loads((LUA / "shared/Translate/EN/IG_UI.json").read_text())
        for toggle in self.g.KnoxScanner.TOGGLES.values():
            self.assertIn("IGUI_KnoxScanner_" + toggle, translations)
            self.assertIn("IGUI_KnoxScanner_" + toggle + "_tip", translations)

    def test_zombie_scan_is_skipped_when_off_cooling_down_or_disabled(self):
        self.poll()
        self.assertEqual(self.g.scans, 0)
        self.lua.execute("for i = 1, 40 do zombies[i] = zombieAt(9005, 9005) end")
        self.poll()
        self.poll()
        self.poll()
        self.assertEqual(self.g.scans, 1)
        self.g.clock.age += 6
        self.g.opts.horde = False
        self.poll()
        self.g.opts.horde, self.g.opts.enabled = True, False
        self.poll()
        self.assertEqual(self.g.scans, 1)

    def test_text_with_quotes_stays_valid_json(self):
        self.g.KnoxScanner.emit("request", 'He said "run" \\ fast')
        self.assertEqual(json.loads(list(self.g.written.values())[0])["text"], 'He said "run" \\ fast')

    def test_named_trip_breakage_fight_and_recovery(self):
        self.g.opts.names = True
        self.lua.execute("me.held={hp=1,getCondition=function(o) return o.hp end,getDisplayName=function() return 'Bat' end}")
        self.poll()
        self.lua.execute("me.vehicle={label='School Bus',getId=function() return 43 end,getDriver=function() return me end}; me.held.hp=0")
        self.g.clock.minute = 19
        self.g.clock.age += 1 / 60
        self.g.me.kills = 7
        self.poll()
        self.g.me.vehicle = None
        self.poll()
        self.poll()
        rows = [json.loads(line) for line in self.g.written.values()]
        self.assertEqual([r["kind"] for r in rows], ["trip", "breakage", "fight", "trip"])
        self.assertTrue(all(r["character"] == "Audrey Cook" and "14:19" in r["content"] for r in rows))
        self.assertIn("took the wheel", rows[0]["text"])
        self.assertIn("countryside", rows[-1]["text"])
        self.assertIn("Bat broke", rows[1]["text"])
        self.assertIn("7 in one game minute", rows[2]["text"])

    def test_rename_records_only_accepted_changes_and_preserves_handler(self):
        self.lua.execute('''local function rename(_,button,player,item)
            if button.internal == "OK" and button.label ~= "" then item.name=button.label end
            return "vanilla"
        end
        ISInventoryPaneContextMenu={onRenameBagClick=rename,onRenameFoodClick=rename}
        handlers.OnGameStart()
        bag={name="Garbage Bag",getName=function(o) return o.name end}
        renameBag=ISInventoryPaneContextMenu.onRenameBagClick
        assert(renameBag(nil,{internal="CANCEL",label="x"},me,bag)=="vanilla")
        assert(renameBag(nil,{internal="OK",label=""},me,bag)=="vanilla")
        assert(renameBag(nil,{internal="OK",label='szils "dont touch"'},me,bag)=="vanilla")
        ''')
        self.assertEqual(len(self.lines()), 1)
        self.assertIn('szils "dont touch"', self.lines()[0])

    def test_pickup_quantity_and_item_label_are_unambiguous(self):
        self.poll()
        self.lua.execute('''opts.names = true
            local dest={getItemWithID=function(_,id)
                return {getDisplayName=function() return id==4 and '3 x "Butter"' or 'Butter' end}
            end}
            me.pending={}
            for id=1,4 do me.pending[id]={dest=dest,action={}} end
            KnoxScanner.state.pendingLoot=me.pending
            KnoxScanner.poll()''')
        facts = [json.loads(r)["text"] for r in self.g.written.values()]
        self.assertCountEqual(facts, [
            'Audrey Cook picked up 3 x "Butter".',
            'Audrey Cook picked up 1 x ' + json.dumps('3 x "Butter"') + '.',
        ])

    def test_fence_fall_and_injury_use_local_observations(self):
        self.lua.execute('''local function state(id) return {instance=function() return id end} end
            ClimbOverFenceState=state(1); ClimbOverWallState=state(2)
            PlayerFallingState=state(3); PlayerFallDownState=state(4)
            function me:getZ() return self.z or 0 end
            KnoxScanner.poll()
            handlers.OnAIStateChange({},1,nil)
            handlers.OnAIStateChange(me,1,nil)
            me.x=me.x+1; handlers.OnAIStateChange(me,0,1)
            handlers.OnAIStateChange(me,2,0); handlers.OnAIStateChange(me,0,2)
            me.z=2; handlers.OnAIStateChange(me,3,0); me.z=0; handlers.OnAIStateChange(me,4,3)
            handlers.OnPlayerGetDamage(me,"FALLDOWN",12)
            handlers.OnPlayerGetDamage(me,"BLEEDING",3)
            ''')
        self.assertEqual([json.loads(r)["text"] for r in self.g.written.values()], [
            "A survivor climbed over a fence.", "A survivor tried to climb a high wall and ended up on the same tile.",
            "A survivor fell 2 floors.", "A survivor took damage in a fall."])

    def test_clothing_diff_and_driver_start(self):
        self.lua.execute('''ISInventoryPaneContextMenu={}; handlers.OnGameStart(); KnoxScanner.poll()
            local hat={getID=function() return 9 end,getDisplayName=function() return "Cowboy Hat" end}
            function instanceof(o,t) return t=="Clothing" and o==hat end
            function me:getWornItems() return {size=function() return 1 end,getItemByIndex=function() return hat end} end
            handlers.OnClothingUpdated(me); handlers.OnClothingUpdated(me)
            opts.names=true
            local tank={getContainerCapacity=function() return 50 end,getContainerContentAmount=function() return 4 end}
            me.vehicle={label="Van",isDriver=function() return true end,getDriver=function() return me end,
                getPartById=function() return tank end,isEngineRunning=function() return true end,getId=function() return 43 end}
            assert(ISStartVehicleEngine.perform({character=me})=="vanilla")
            KnoxScanner.poll(); me.vehicle=nil; KnoxScanner.poll()
            ''')
        rows = [json.loads(r) for r in self.g.written.values()]
        self.assertEqual([r["kind"] for r in rows], ["clothing", "engine", "engine", "trip", "trip"])
        self.assertIn("Cowboy Hat", rows[0]["text"])
        self.assertIn("fuel gauge at 8%", rows[1]["text"])
        self.assertTrue(all(r["vehicle_id"] == 43 and r["content"].endswith(" [vehicle 43]") for r in rows[1:]))

    def test_skill_only_for_local_milestone(self):
        self.poll()
        self.g.handlers.LevelPerk(self.g.me, "Tailoring", 4, True)
        self.g.handlers.LevelPerk(self.g.me, "Tailoring", 5, False)
        self.g.handlers.LevelPerk(self.g.me, "Tailoring", 10, True)
        self.assertEqual(len(self.lines()), 1)
        self.assertIn("level 10 in Tailoring", self.lines()[0])

    def test_farm_visit_then_new_shared_day(self):
        self.poll()
        self.g.mapZone, self.g.me.x, self.g.opts.names = "FarmLand", 9100, True
        self.poll()
        self.poll()
        self.g.clock.age += 24
        self.poll()
        rows = [json.loads(line) for line in self.g.written.values()]
        self.assertEqual([r["kind"] for r in rows], ["farm", "daybreak"])
        self.assertEqual(rows[0]["character"], "Audrey Cook")
        self.assertNotIn("character", rows[1])
        self.assertEqual(rows[1]["day"], 13)

    def test_loot_and_observed_animal_outcomes(self):
        self.poll()
        self.lua.execute('''ISInventoryPaneContextMenu={}; handlers.OnGameStart()
            local item={getID=function() return 1 end,getDisplayName=function() return "Butter" end}
            local src={isInCharacterInventory=function() return false end}
            local dst={isInCharacterInventory=function() return true end,getItemWithID=function(_,id) if acquired and id==1 then return item end end}
            local a={character=me,srcContainer=src,destContainer=dst,queueList={{items={item, {getID=function() return 2 end}}}}}
            ISInventoryTransferAction.start(a); assert(ISInventoryTransferAction.perform(a)=="vanilla"); acquired=true; KnoxScanner.poll()
            a.srcContainer=dst; ISInventoryTransferAction.perform(a)
            local body={getCustomName=function() return "Kid" end}
            assert(AnimalContextMenu.doAnimalBodyMenu({},0,body)=="vanilla")
            AnimalContextMenu.doAnimalBodyMenu({},0,body)
            local h={closed=true,getObjectIndex=function() return 1 end,isDoorClosed=function(o) return o.closed end}
            a.hutch=h; ISToggleHutchDoor.start(a); h.closed=false; ISToggleHutchDoor.perform(a)
            ''')
        self.poll()
        self.poll()
        rows = [json.loads(line) for line in self.g.written.values()]
        self.assertEqual([r["kind"] for r in rows], ["loot", "animal", "animal"])
        self.assertTrue(all(word in row["text"] for word,row in zip(("Butter", "Kid", "hutch"),rows)))

    def test_dead_player_is_not_polled(self):
        self.poll()
        self.g.me.dead, self.g.me.bites = True, 3
        self.poll()
        self.assertEqual(self.lines(), [])

    def test_storms_days_and_request_key(self):
        period = self.lua.eval("function(kind) return {isBlizzard=function() return kind == 'b' end,"
                               "isTropicalStorm=function() return false end, isThunderStorm=function() return kind == 't' end} end")
        self.g.handlers.OnWeatherPeriodStart(period("rain"))
        self.g.handlers.OnWeatherPeriodStart(period("t"))
        self.g.handlers.EveryDays()
        self.g.me.hours = 24 * 14
        self.g.handlers.EveryDays()
        self.g.handlers.OnKeyPressed(0)
        self.g.handlers.OnKeyPressed(33)
        self.g.opts.requestKey = 33
        self.g.handlers.OnKeyPressed(33)
        self.assertEqual([line.split(" | ")[3] for line in self.lines()], [
            "A thunderstorm is rolling in.", "A survivor has lasted 14 days.", "A survivor is asking for a broadcast."])


if __name__ == "__main__":
    unittest.main()
