-- Capture point designations: NATO-initial letters, full-word prose headers,
-- and positional re-lettering that leaves no gaps or duplicates.
-- Live report this pins: five points named Point Alpha..Echo rendered their
-- NATO words' FINAL characters - A O E A O - because the letter parsers took
-- the name's last character instead of the designation's initial.
SERVER=false; CLIENT=false; CON={ FlagNames = { "Alpha", "Bravo", "Charlie", "Delta", "Echo", "Foxtrot", "Golf", "Hotel", "India", "Juliett", "Kilo", "Lima" } }
function IsValid(x) return type(x)=='table' and not x.invalid end
-- functionFrom loads the extracted chunk with `append` glued on so the
-- chunk's file-scope locals survive: `return name, ch` etc.
local function functionFrom(path,startMarker,endMarker,append)
 local f=assert(io.open(path)); local s=f:read('*a'); f:close(); local a=assert(s:find(startMarker,1,true)); local b=assert(s:find(endMarker,a,true)); return assert(loadstring(s:sub(a,b-1).."\n"..(append or "")))
end

-- Server snapshot letter (sv_conquest.lua caphud_sync): the tile byte is the
-- NATO designation's INITIAL (final word's first character).
cp={nw={con_name="Point Bravo"},GetNWString=function(self,k,d) return self.nw[k] or d end}
local snap=functionFrom('gamemode/sv_conquest.lua','local name = string.upper( cp:GetNWString( "con_name", "Point ?" ) )','local pos = cp:GetPos()','return name, ch')
local _,ch=snap()
assert(ch=="B","tile letters are NATO initials, not final characters")
for _,pair in ipairs({{"Point Alpha","A"},{"Point Charlie","C"},{"Point Delta","D"},{"Point Echo","E"},{"Point Xray","X"}}) do
	cp.nw.con_name=pair[1]
	local _,letter=snap()
	assert(letter==pair[2],"initial of "..pair[1])
end
cp.nw.con_name=""
local _,letter=snap()
assert(letter==nil or letter=="?","unnamed points degrade to a placeholder, not a stray letter")

-- Client prose designation (cl_hud.lua zone header): full NATO word.
local designation=functionFrom('gamemode/cl_hud.lua','local function captureDesignation( cp )','-- The capture zone where the local player currently stands','return captureDesignation( cp )')
cp.nw.con_name="Point Bravo"
assert(designation()=="BRAVO","prose header carries the full NATO word")
cp.nw.con_name="Point Echo"
assert(designation()=="ECHO")
cp.nw.con_name=""
assert(designation()=="?","unnamed points degrade to ?")

-- Server re-lettering (sv_editor.lua): every live point is stamped by its
-- position among LIVE points, so deletes close gaps and nothing repeats.
local renumber=functionFrom('gamemode/sv_editor.lua','local function renumberPoints()','function CON.Editor.CreateCapture','return renumberPoints()')
local function point(name) return {n=name,named=0,GetNWString=function(self) return self.n end,SetPointName=function(self,v) self.named=self.named+1; self.n=v end} end
local a,b,c=point("Point Alpha"),point("Point Bravo"),point("")
CON.Register={capture={a,b,c}}
renumber()
assert(a.n=="Point Alpha" and b.n=="Point Bravo" and c.n=="Point Charlie","unnamed points letter positionally with no gaps")
assert(a.named==1 and b.named==1,"already-named points are re-stamped, not skipped")

-- A deletion closes the gap instead of stranding the later letters.
local d=point("")
CON.Register.capture={b,c,d}
renumber()
assert(b.n=="Point Alpha" and c.n=="Point Bravo" and d.n=="Point Charlie","deletions close gaps; designations stay sequential and unique")

-- Invalid register entries consume no designation.
local dead=point("Point Zombie"); dead.invalid=true
local e=point("")
CON.Register.capture={dead,e}
renumber()
assert(e.n=="Point Alpha" and dead.n=="Point Zombie","invalid register entries are skipped without consuming a letter")

-- Beyond the configured names the numbering fallback keeps placements valid.
local many={}
for i=1,#CON.FlagNames+1 do many[i]=point("") end
CON.Register.capture=many
renumber()
assert(many[#CON.FlagNames].n=="Point Lima" and many[#CON.FlagNames+1].n=="Point 13","past the table the naming falls back to numbering")

print("Capture NATO-initial letters, prose designations and positional re-lettering passed")
