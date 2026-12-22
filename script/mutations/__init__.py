from .launch_and_runtime import MUTANTS as launch_and_runtime
from .setup_and_safety import MUTANTS as setup_and_safety
from .config_and_finder import MUTANTS as config_and_finder
from .editing_and_names import MUTANTS as editing_and_names
from .window_launch_and_tools import MUTANTS as window_launch_and_tools
from .sync_and_review import MUTANTS as sync_and_review
from .updates import MUTANTS as updates

# Preserve the runner’s numbered selections.
MUTANTS = [
    *launch_and_runtime,
    *setup_and_safety,
    *config_and_finder,
    *editing_and_names,
    *window_launch_and_tools,
    *sync_and_review,
    *updates,
]
