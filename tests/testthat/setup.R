Sys.setenv("USER_APP_FILE_HOME_DIR" = "../../data/auxiliary/user-files")
remotes::install_github("movestore/moveapps-sdk-r-package")
moveapps::logger.init()
library("moveapps")
Sys.setenv("APP_ARTIFACTS_DIR" = "../../data/output/")

moveapps::clearRecentOutput()
# the system under test (sut)
source(file.path("..", "..", "./RFunction.R"))