from pathlib import Path
import unittest
from lupa.lua51 import LuaRuntime


SOURCE = Path(__file__).resolve().parents[1] / "KnoxScanner/42/media/lua/client/KnoxScannerGoods.lua"
FIXTURE = """
package.preload.KnoxScanner = function() end
local function event()
    local e = {}
    e.Add = function(fn) e.callback = fn end
    e.Remove = function(fn) assert(fn == e.callback); e.callback = nil end
    return e
end
Events = {OnGameStart=event(), EveryOneMinute=event()}
opts = {enabled=true, stash=true, meal=true, craft=true}
written = {}
KnoxScanner = {state={}, on=function(id) return opts[id] end,
    emit=function(kind, line) written[#written+1] = kind .. ": " .. line end}
player = {isDead=function() return false end}
function getSpecificPlayer(index) return player end
function getTextOrNull(key) return key == 'IGUI_ContainerTitle_crate' and 'Crate' end
function instanceof(o, kind) return o.kind == kind end
mp = true
function isClient() return mp end
function list(...)
    local a = {...}
    function a:get(i) return self[i+1] end
    function a:size() return #self end
    function a:add(o) table.insert(self, o) end
    return a
end
ArrayList = {new=list}
function container(kind, inventory)
    local c = {items=list(), getType=function() return kind end,
        getContainingItem=function() end, isInCharacterInventory=function() return inventory end}
    function c:getItemWithID(id)
        for _, o in ipairs(self.items) do if o.id == id then return o end end
    end
    function c:getItems() return self.items end
    return c
end
inv, dest = container('inventory', true), container('crate', false)
function player:getInventory() return inv end
function item(id, name, kind)
    local script = {getDisplayName=function() return name end, getFullName=function() return "Base." .. name end}
    return {id=id, kind=kind, getID=function() return id end, getScriptItem=function() return script end,
        getContainer=function() return inv end, getFullType=script.getFullName}
end
local function vanilla() return 'vanilla' end
ISDropWorldItemAction = {perform=vanilla}
ISInventoryTransferAction = {start=vanilla, checkQueueList=vanilla, perform=function(a)
    table.remove(a.queueList, 1); return 'vanilla' end}
ISEatFoodAction = {start=vanilla, perform=vanilla}
ISHandcraftAction = {start=function(a) a.craftStarted = true; return 'vanilla' end,
    perform=vanilla, performRecipe=vanilla}
function tick() Events.EveryOneMinute.callback() end
function transfer(i, d)
    return {character=player, srcContainer=inv, destContainer=d, queueList={{items={i}}}}
end
ItemTag = {SMOKABLE=1}
function meal()
    local food = item(8, 'Apple', 'Food')
    food.hunger = -0.2
    food.getHungChange = function(o) return o.hunger end
    food.getBaseHunger = function() return -0.2 end
    food.hasTag = function() return false end
    food.isBurnt = food.hasTag
    food.isCooked = food.hasTag
    food.isRotten = food.hasTag
    food.isFresh = function() return true end
    inv.items = list(food)
    return {character=player, container=inv, item=food, isEatingRemaining=function(a) return a.whole end}
end
ResourceType = {Item=1}
function craft()
    local input = item(1, 'Thread')
    local tool = item(2, 'Needle')
    local product = item(3, 'Patch')
    inv.items = list(input, tool, item(4, 'Patch'))
    local output = {getResourceType=function() return 1 end,
        getPossibleResultItems=function() return list(product:getScriptItem()) end}
    local recipe = {getOutputs=function() return list(output) end}
    return {character=player, items=list(input, tool), craftRecipe=recipe}, product
end
"""


class Goods(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime()
        self.lua.execute((SOURCE.parent.parent / "shared/KnoxScanner.lua").read_text())
        quote = self.lua.globals().KnoxScanner.quoted
        self.lua.execute(FIXTURE)
        self.lua.globals().KnoxScanner.quoted = quote
        self.lua.execute(SOURCE.read_text())
        self.lua.execute("Events.OnGameStart.callback()")

    def check(self, scenario, *expected):
        self.lua.execute(scenario)
        self.assertEqual(list(self.lua.globals().written.values()), list(expected))

    def test_stash_identifies_a_renamed_bag_as_a_bag(self):
        self.check('''opts.names=true
            local butter=item(6,'Butter'); inv.items=list(butter)
            local bag=item(7,'Tote Bag')
            function bag:isCustomName() return true end
            function bag:getName() return 'Gun Safe' end
            function dest:getContainingItem() return bag end
            local action=transfer(butter, dest)
            ISInventoryTransferAction.start(action); ISInventoryTransferAction.perform(action)
            dest.items=list(butter); inv.items=list(); tick()''',
            'stash: A survivor put Butter in Tote Bag labeled "Gun Safe".')

    def test_transfer_matches_ids_and_excludes_carried_containers(self):
        self.check("""
            local a,b = item(6,'Nail'), item(7,'Nail')
            inv.items = list(a,b)
            local action = transfer(a, dest)
            assert(ISInventoryTransferAction.start(action)=='vanilla')
            table.insert(action.queueList[1].items, b)
            assert(ISInventoryTransferAction.checkQueueList(action)=='vanilla')
            assert(ISInventoryTransferAction.perform(action)=='vanilla')
            tick(); assert(#written==0)
            dest.items = list(a,b); inv.items = list(); tick(); tick()
            local other = transfer(a, inv)
            ISInventoryTransferAction.start(other); ISInventoryTransferAction.perform(other); tick()
        """, "stash: A survivor put 2 x Nail in Crate.")

    def test_world_drop_waits_for_exact_item_on_the_destination_square(self):
        self.check("""
            local paper = item(12, 'Paper')
            local world = list({getItem=function() return item(13,'Paper') end})
            local sq = {getWorldObjects=function() return world end}
            assert(ISDropWorldItemAction.perform({character=player,item=paper,sq=sq})=='vanilla')
            tick(); assert(#written==0)
            world:add({getItem=function() return paper end}); tick(); tick()
        """, "stash: A survivor dropped Paper on the ground.")

    def test_meal_reports_observed_change_and_missing_remaining_serving(self):
        self.check("""
            local a = meal()
            assert(ISEatFoodAction.start(a)=='vanilla')
            assert(ISEatFoodAction.perform(a)=='vanilla')
            tick(); a.item.hunger=-0.15; tick()
            a.whole=true; ISEatFoodAction.start(a); inv.items=list()
            ISEatFoodAction.perform(a); tick()
        """, "meal: A survivor ate 25% of Apple (fresh).", "meal: A survivor ate 75% of Apple (fresh).")

    def test_cancelled_and_unconfirmed_actions_are_silent(self):
        self.check("""
            local a = meal()
            ISEatFoodAction.start(a); a.item.hunger=-0.05; tick()
            local b = meal()
            ISEatFoodAction.start(b); ISEatFoodAction.perform(b)
            tick(); tick(); tick(); b.item.hunger=-0.05; tick()
            local c = meal()
            ISEatFoodAction.start(c); ISEatFoodAction.perform(c)
            opts.meal=false; c.item.hunger=-0.1; tick(); opts.meal=true; tick()
        """)

    def test_mp_craft_waits_for_new_output_and_changed_selected_input(self):
        self.check("""
            local action, product = craft()
            assert(ISHandcraftAction.start(action)=='vanilla')
            assert(ISHandcraftAction.perform(action)=='vanilla')
            tick(); inv.items:add(product); tick(); assert(#written==0)
            table.remove(inv.items, 1); tick(); tick()
        """, "craft: A survivor crafted Patch with Thread.")

    def test_sp_craft_uses_engine_results(self):
        self.check("""
            mp=false
            local a, product = craft()
            a.logic = {
                getCreatedOutputItems=function(_, products) products:add(product) end,
                getRecipeData=function() return {getAllConsumedItems=function() return list(a.items:get(0)) end} end}
            ISHandcraftAction.start(a); assert(ISHandcraftAction.performRecipe(a)=='vanilla')
            ISHandcraftAction.perform(a); tick()
        """, "craft: A survivor crafted Patch with Thread.")

    def test_idle_polls_do_no_inventory_reads_and_failed_observations_expire(self):
        self.check("""
            local reads = 0
            function dest:getItemWithID() reads = reads + 1 end
            for i=1,2000 do KnoxScanner.pollGoods() end
            assert(reads==0)
            local paper = item(1, 'Paper')
            inv.items = list(paper)
            local a = transfer(paper, dest)
            ISInventoryTransferAction.start(a); ISInventoryTransferAction.perform(a)
            for i=1,2000 do KnoxScanner.pollGoods() end
            assert(reads==4 and KnoxScanner.state.goodsPending==nil)
        """)
