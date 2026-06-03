execute as @a[scores={lobby_left=1..}] run advancement revoke @s only lobby_center_spawn:enter_lobby
scoreboard players set @a[scores={lobby_left=1..}] lobby_left 0
