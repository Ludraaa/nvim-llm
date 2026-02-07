from setuptools import setup, find_packages

setup(
    name="lm",
    version="0.1",
    py_modules=["lm"],
    packages=find_packages(),
    install_requires=["typer", "requests"],
    entry_points={
        "console_scripts": [
            "lm=cli.main:app",
        ],
    },
)

