local M={}
local loaded=false
local lastHurt=-100
local lastDodge=-100
local lastAttack=-100
local cues={attack={"/VO/Zagreus_0223","/VO/Zagreus_0224"},
            special={"/VO/Zagreus_0224","/VO/Zagreus_0225"},
            hurt={"/VO/Zagreus_0246","/VO/Zagreus_0249","/VO/Zagreus_0251","/VO/Zagreus_0252"},
            dodge={"/VO/Zagreus_0223","/VO/Zagreus_0224"}}
local function now() return game.GetTime and game.GetTime({}) or os.clock() end
function M.onRoomEnter()
    if config and config.voiceEnabled==false then return end
    if type(game.LoadVoiceBank)=="function" then
        local ok,result=pcall(game.LoadVoiceBank,{Name="Zagreus",IgnoreAssert=true})
        loaded=ok and result~=false
    end
end
function M.playEmote(kind,id,arm)
    if config and config.voiceEnabled==false then return end
    if not loaded or not id or type(game.PlaySpeech)~="function" then return end
    local t=now()
    if kind=="dodge" then
        if t-lastDodge<0.25 then return end
        lastDodge=t
    elseif kind=="hurt" then
        if t-lastHurt<0.6 then return end
        lastHurt=t
    else
        if t-lastAttack<0.25 then return end
        lastAttack=t
    end
    local options=cues[kind]
    if options then pcall(game.PlaySpeech,{Name=options[math.random(#options)],Id=id,UseSubtitles=false}) end
end
-- Only replace the local hero's vocal cues. All other sounds, including
-- enemies, dialogue and other players, pass through unchanged.
function M.route(base,args,heroId,scope,...)
    if not heroId or type(args)~="table" or type(args.Name)~="string" then return base(args,...) end
    if args.Id~=heroId and not (args.Id==nil and scope=="dodge") then return base(args,...) end
    local event=args.Name:match("^/VO/MelinoeEmotes/(.+)$")
    if not event then return base(args,...) end
    if config and config.voiceEnabled==false then return 0 end
    if event=="EmoteHurt" or event=="EmoteStunned" or event=="EmoteGasping" then
        M.playEmote("hurt",heroId)
        return 0
    end
    if event=="EmoteDodging" or event=="EmoteEvading" then
        -- ZagreusEmotes is referenced by some vanilla enemy weapons, but
        -- is not a registered event in the retail player audio banks.
        M.playEmote("dodge",heroId)
        return 0
    end
    if event:find("Attacking",1,true) or event:find("Charging",1,true) then return 0 end
    return base(args,...)
end
return M
