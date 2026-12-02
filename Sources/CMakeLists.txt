harfbuzzswift_add_c_module(CHarfBuzz harfbuzz)

harfbuzzswift_add_library(HarfBuzzSwift)
target_link_libraries(HarfBuzzSwift PUBLIC
  CHarfBuzz)
