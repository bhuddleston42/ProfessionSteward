local _, S = ...
S.RegisterProfiles({
    title="Profession Steward", note="Trainer reminders and bag icons transfer. Projects, orders and recipe progress stay here.",
    defaults={trainer=true,materialBadges=true},
    upgrade=function(v)
        if v.materialBadges==nil then v.materialBadges=true end
    end,
    read=function() return {trainer=S.TrainerRemindersEnabled(),materialBadges=S.MaterialBadgesEnabled()} end,
    write=function(v,old)
        if v.trainer~=old.trainer then S.SetTrainerReminders(v.trainer) end
        if v.materialBadges~=old.materialBadges then S.SetMaterialBadges(v.materialBadges) end
        if S.reminderToggle then S.reminderToggle:SetChecked(v.trainer) end
    end,
})
