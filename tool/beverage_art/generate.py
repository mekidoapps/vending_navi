"""Compile the local 64 × 64 SVG illustrations into Flutter drawing commands."""
import argparse
import math
import re
import subprocess
from pathlib import Path
from xml.etree import ElementTree

HERE = Path(__file__).resolve().parent
APP = HERE.parents[1]
OUTPUT = APP / 'lib/shared/widgets/beverage_art_data.dart'
GENRES = APP / 'lib/features/product_master/domain/entities/product_genre.dart'
SVG = '{http://www.w3.org/2000/svg}'
NUMBER = r'-?(?:\d+(?:\.\d+)?|\.\d+)'
COMMANDS = {
    'M': ('moveTo', 2), 'L': ('lineTo', 2), 'Q': ('quadraticBezierTo', 4),
    'C': ('cubicTo', 6), 'H': ('lineTo', 1), 'V': ('lineTo', 1), 'Z': ('close', 0),
}


def number(value):
    return format(float(value), '.10g')


def color(value, opacity=1):
    if value in (None, 'none'):
        return 'null'
    if not re.fullmatch('#[A-Fa-f0-9]{6}', value):
        raise ValueError(f'Expected a six-digit color, received {value}')
    alpha = round(255 * float(opacity))
    return f'Color(0x{alpha:02X}{value[1:]})'


def path_calls(data):
    tokens = re.findall(r'[A-Za-z]|' + NUMBER, data)
    if ''.join(tokens) != re.sub(r'[ ,\n]', '', data):
        raise ValueError(f'Unsupported SVG path syntax: {data}')
    remaining = iter(tokens)
    x, y = '0', '0'
    start = (x, y)
    for command in remaining:
        method, arity = COMMANDS[command]
        args = [number(next(remaining)) for _ in range(arity)]
        if command == 'H':
            args = [args[0], y]
        elif command == 'V':
            args = [x, args[0]]
        if args:
            x, y = args[-2:]
        if command == 'M':
            start = (x, y)
        elif command == 'Z':
            x, y = start
        yield f"..{method}({', '.join(args)})"


def compile_element(element):
    attrs = element.attrib
    tag = element.tag.removeprefix(SVG)
    if tag == 'g':
        rotation = re.fullmatch(rf'rotate\(({NUMBER}) ({NUMBER}) ({NUMBER})\)', attrs['transform'])
        if rotation is None:
            raise ValueError(f'Unsupported group transform: {attrs["transform"]}')
        angle, cx, cy = rotation.groups()
        yield 'canvas.save();'
        yield f'canvas.translate({cx}, {cy});'
        yield f'canvas.rotate({number(math.radians(float(angle)))});'
        yield f'canvas.translate(-{cx}, -{cy});'
        for child in element:
            yield from compile_element(child)
        yield 'canvas.restore();'
        return

    if tag == 'path':
        expression = 'Path()' + ''.join(path_calls(attrs['d']))
    elif tag == 'ellipse':
        x, y, rx, ry = [float(attrs[k]) for k in ('cx', 'cy', 'rx', 'ry')]
        bounds = ', '.join(number(v) for v in (x - rx, y - ry, rx * 2, ry * 2))
        expression = f'Path()..addOval(const Rect.fromLTWH({bounds}))'
    elif tag == 'rect':
        bounds = ', '.join(number(attrs[k]) for k in ('x', 'y', 'width', 'height'))
        radius = number(attrs['rx'])
        expression = (f'Path()..addRRect(RRect.fromRectAndRadius(const Rect.fromLTWH({bounds}), '
                      f'const Radius.circular({radius})))')
    else:
        raise ValueError(f'Unsupported SVG shape: {tag}')

    fill = color(attrs.get('fill'), attrs.get('opacity', 1))
    args = 'null' if fill == 'null' else f'const {fill}'
    if 'stroke' in attrs:
        stroke = color(attrs['stroke'])
        width = number(attrs.get('stroke-width', 1))
        args += f', const {stroke}, {width}'
    yield f'mark({expression}, {args});'


def generate():
    entries = re.findall(r"(\w+)\(id: '([^']+)', label:", GENRES.read_text(encoding='utf-8'))
    svg_dir = HERE / 'svg'
    art_ids = {path.stem for path in svg_dir.glob('*.svg')}
    genre_ids = {identifier for _, identifier in entries}
    if not entries or art_ids != genre_ids | {'unknown'}:
        raise ValueError('The SVG filenames must match the genre master and unknown fallback.')

    backgrounds, drawings = [], []
    for member, identifier in [*entries, (None, 'unknown')]:
        case = f'ProductGenre.{member}' if member else 'null'
        root = ElementTree.parse(svg_dir / f'{identifier}.svg').getroot()
        background = root[0]
        if (root.get('viewBox') != '0 0 64 64' or background.tag != SVG + 'rect'
                or background.get('rx') != '14'):
            raise ValueError(f'{identifier} requires a 64 × 64 viewBox and 14px rounded background.')
        backgrounds.append(f"  {case} => {color(background.get('fill'))},")
        drawings.append(f'    case {case}:')
        for element in root[1:]:
            drawings.extend(f'      {line}' for line in compile_element(element))
        drawings.append('      return;')

    return '\n'.join([
        '// Generated from tool/beverage_art/svg/ by tool/beverage_art/generate.py.',
        '// Edit the SVG originals to change the illustration.',
        "part of 'beverage_art.dart';", '',
        'Color _background(ProductGenre? genre) => switch (genre) {', *backgrounds, '};', '',
        'void _drawBeverage(Canvas canvas, ProductGenre? genre) {',
        '  final paint = Paint()..strokeCap = StrokeCap.round..strokeJoin = StrokeJoin.round;',
        '  void mark(Path path, Color? fill, [Color? stroke, double width = 1]) {',
        '    if (fill != null) {',
        '      paint..style = PaintingStyle.fill..color = fill;',
        '      canvas.drawPath(path, paint);',
        '    }',
        '    if (stroke != null) {',
        '      paint..style = PaintingStyle.stroke..strokeWidth = width..color = stroke;',
        '      canvas.drawPath(path, paint);',
        '    }',
        '  }', '  switch (genre) {', *drawings, '  }', '}', '',
    ])


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--check', action='store_true', help='report generator drift without editing files')
    args = parser.parse_args()
    command = ['dart', 'format', '--output=show', '--show=none', '--summary=none', '--stdin-name', str(OUTPUT)]
    generated = subprocess.run(command, input=generate(), capture_output=True, encoding='utf-8', check=True)
    if args.check:
        if OUTPUT.read_text(encoding='utf-8') != generated.stdout:
            raise SystemExit('Artwork is out of date. Run python3 tool/beverage_art/generate.py.')
        print('Beverage SVG and Flutter drawing commands match.')
    else:
        OUTPUT.write_text(generated.stdout, encoding='utf-8')
