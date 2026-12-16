#!/usr/bin/env python3
"""Run Itemdex from anywhere:  python path/to/itemdex/dex.py <command>"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from itemdex.cli import main  # noqa: E402

if __name__ == "__main__":
    sys.exit(main())
