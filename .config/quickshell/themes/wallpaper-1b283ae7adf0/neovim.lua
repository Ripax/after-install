return {
  {
    "omacom/aether.nvim",
    branch = "v3",
    name = "aether",
    priority = 1000,
    opts = {
      colors = {
        bg         = "#210d06",
        dark_bg    = "#210d06",
        darker_bg  = "#210d06",
        lighter_bg = "#3b2a25",

        fg         = "#a1a1a1",
        dark_fg    = "#878382",
        light_fg   = "#babfc0",
        bright_fg  = "#d4dddf",
        muted      = "#6e6663",

        red        = "#d3dcde",
        yellow     = "#32402a",
        orange     = "#a7b09c",
        green      = "#3b4c31",
        cyan       = "#210c06",
        blue       = "#455436",
        purple     = "#60583e",
        brown      = "#49603b",

        bright_red    = "#d3dcde",
        bright_yellow = "#32402a",
        bright_green  = "#3b4c31",
        bright_cyan   = "#210c06",
        bright_blue   = "#455436",
        bright_purple = "#60583e",

        accent               = "#455436",
        cursor               = "#a1a1a1",
        foreground           = "#a1a1a1",
        background           = "#210d06",
        selection             = "#3b2a25",
        selection_foreground = "#a1a1a1",
        selection_background = "#3b2a25",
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
