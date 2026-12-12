return {
  {
    "omacom/aether.nvim",
    branch = "v3",
    name = "aether",
    priority = 1000,
    opts = {
      colors = {
        bg         = "#241b20",
        dark_bg    = "#241b20",
        darker_bg  = "#241b20",
        lighter_bg = "#352830",

        fg         = "#f1ded6",
        dark_fg    = "#b9a5a9",
        light_fg   = "#f8e9de",
        bright_fg  = "#fff4e8",
        muted      = "#88737c",

        red        = "#ec8077",
        yellow     = "#e2bf79",
        orange     = "#e69b68",
        green      = "#a9b980",
        cyan       = "#79b9aa",
        blue       = "#85aeca",
        purple     = "#bf96bc",
        brown      = "#ba8b73",

        bright_red    = "#ec8077",
        bright_yellow = "#e2bf79",
        bright_green  = "#a9b980",
        bright_cyan   = "#79b9aa",
        bright_blue   = "#85aeca",
        bright_purple = "#bf96bc",

        accent               = "#85aeca",
        cursor               = "#f1ded6",
        foreground           = "#f1ded6",
        background           = "#241b20",
        selection             = "#352830",
        selection_foreground = "#f1ded6",
        selection_background = "#352830",
      },
    },
  },
  {
    "LazyVim/LazyVim",
    opts = {
      colorscheme = "aether",
    },
  },
}
