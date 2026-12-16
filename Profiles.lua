local _, S = ...
S.RegisterProfiles({
    title="Profession Steward", note="Only trainer reminders transfer. Projects, orders and recipe progress stay here.",
    defaults={trainer=true},
    read=function() return {trainer=S.TrainerRemindersEnabled()} end,
    write=function(v)
        S.SetTrainerReminders(v.trainer)
        if S.reminderToggle then S.reminderToggle:SetChecked(v.trainer) end
    end,
})
