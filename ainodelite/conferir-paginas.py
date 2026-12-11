# Trava a publicação se alguma página de vendas (que tem a tela de pagamento) estiver sem a janela
# "Quer ver com calma depois?" (guardar o WhatsApp de quem desiste). Regra do Arnold, 11/12/2026: todo anúncio cai em página com essa janela.
# Uso: python3 ainodelite/conferir-paginas.py   (para colocar numa página nova: cole captar-quem-desiste.snippet.html antes do </body>)
import pathlib,sys
aqui=pathlib.Path(__file__).parent
ruins=[p.name for p in sorted(aqui.glob('*.html')) if 'id="pgf"' in p.read_text(encoding='utf-8') and 'lite_interesse' not in p.read_text(encoding='utf-8') and not any(x in p.name for x in ('teste','-v2','-novo'))]
if ruins: print('TRAVADO. Página de vendas sem a janela "Quer ver com calma depois?":',', '.join(ruins));sys.exit(1)
print('páginas de vendas ok: todas têm a janela')
