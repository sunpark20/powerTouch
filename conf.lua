function love.conf(t)
    t.title = "PowerTouch"
    t.version = "11.4"
    t.window.width = 480
    t.window.height = 800
    t.window.resizable = true
    t.window.minwidth = 320
    t.window.minheight = 480

    t.modules.joystick = false
    t.modules.physics = false
    t.modules.video = false
end
