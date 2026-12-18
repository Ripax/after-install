return {
  {
    "omacom/aether.nvim",
    branch = "v3",
    name = "aether",
    priority = 1000,
    opts = {
      colors = {
        bg         = "#6a3337",
        dark_bg    = "#6a3337",
        darker_bg  = "#6a3337",
        lighter_bg = "#7b3e2f",

        fg         = "#c16d13",
        dark_fg    = "#b0611a",
        light_fg   = "#d3780c",
        bright_fg  = "#e48404",
        muted      = "#9e5521",

        red        = "#693236",
        yellow     = "#763849",
        orange     = "#753a39",
        green      = "#78394e",
        cyan       = "#7a3a46",
        blue       = "#814240",
        purple     = "#7a3950",
        brown      = "#7c3a52",

        bright_red    = "#693236",
        bright_yellow = "#763849",
        bright_green  = "#78394e",
        bright_cyan   = "#7a3a46",
        bright_blue   = "#814240",
        bright_purple = "#7a3950",

        accent               = "#814240",
        cursor               = "#c16d13",
        foreground           = "#c16d13",
        background           = "#6a3337",
        selection             = "#7b3e2f",
        selection_foreground = "#c16d13",
        selection_background = "#7b3e2f",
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
