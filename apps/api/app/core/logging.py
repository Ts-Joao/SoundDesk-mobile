import logging
import sys

from app.core.config import settings


def setup_logging() -> logging.Logger:
    """Configure root application logging."""
    level_name = settings.LOG_LEVEL.upper()
    level = getattr(logging, level_name, logging.INFO)

    logging.basicConfig(
        level=level,
        format="%(asctime)s | %(levelname)s | %(name)s | %(message)s",
        handlers=[logging.StreamHandler(sys.stdout)],
        force=True,
    )
    return logging.getLogger("sounddesk.api")


logger = setup_logging()
