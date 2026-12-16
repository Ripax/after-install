function authenticationScreen(screens, preferredName) {
    for (let index = 0; index < screens.length; index++) {
        if (screens[index].name === preferredName)
            return screens[index]
    }
    return screens.length > 0 ? screens[0] : null
}