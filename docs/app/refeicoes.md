# Refeições (calorias)

> Parte da [documentação do app](README.md). Estado do código: branch `next` (2026-12-21).

Aba **Refeições**, de cima para baixo:

- **O dia:** setas para o anterior e o próximo (nunca depois de hoje); tocar no nome do dia abre um calendário.
- **Calorias e macros:** quanto falta da meta, com barras; passou, fica laranja e diz quanto. Sem meta, o que foi comido. Tocar em proteína, carboidrato ou gordura mostra os três alimentos do dia que mais deram aquele macro; tocar de novo fecha.
- **Água** (abaixo).
- **Refeições** (café, almoço, lanche, jantar): cada uma com seu **+**. Tocar num item edita, arrastar apaga, segurar oferece "Registrar de novo hoje". Em um dia passado, segurar o nome da refeição oferece "Copiar para hoje".

O ícone de ajustes abre **Meta diária** e **Corpo e balança** ([corpo](corpo-e-sono.md)).

```mermaid
flowchart LR
    A[+ da refeição] --> B{Como adicionar}
    B -->|Buscar| L[Lista embutida<br/>545 alimentos TACO + seus]
    B -->|Código de barras| BC[Seus alimentos → lista → Open Food Facts]
    B -->|Foto ou descrição| E[Servidor /food/estimate<br/>Claude estima itens e gramas]
    L --> Q[Quantidade]
    BC --> Q
    E --> RV[Revisão: renomear, ajustar,<br/>apagar, itens incertos marcados]
    RV --> Q
    Q --> LOG[(food-log.json<br/>App Group)]
    LOG --> HS[Apple Saúde<br/>kcal, proteína, carbo, gordura]
```

## Passo a passo

1. **Refeições → +** na linha da refeição.
2. Escolha como adicionar (`iOS/AddFoodView.swift`):
   - **Buscar** na lista embutida, com + rápido, ou escolher em "Os de sempre";
   - **Foto** (câmera traseira ou galeria);
   - **Código de barras** (EAN-8/13, UPC-E, Code128);
   - **Descrever** em texto livre.
3. **Foto ou descrição** vão para o servidor (`iOS/FoodAPI.swift`): imagem reduzida a 1280 px, JPEG 0,7, `POST <servidor>/food/estimate`, tempo limite de 45 s.
4. **O servidor** (`server/food_estimate.py`) chama a API da Claude (`claude-opus-5-5`, mudável por `FOOD_MODEL`) com um prompt em português pensado em comida caseira brasileira e o catálogo inteiro em cache. A resposta segue um schema JSON. Quando a Claude acerta um item do catálogo, valem os números do catálogo; gramas ficam entre 1 e 3000. Sem `ANTHROPIC_API_KEY`, responde 503.
5. **Revisão** (`iOS/FoodReviewView.swift`): renomear, mudar quantidade, apagar, trocar a refeição. Itens com confiança abaixo de 0,6 aparecem marcados. "Adicionar tudo" grava.
6. **Gravação:** `food-log.json` no App Group e, no Apple Saúde, uma correlação `food` por item com kcal, proteína, carboidrato e gordura (`iOS/HealthFood.swift`). Editar substitui; apagar remove.

**Pratos repetidos:** ao gravar, um item estimado pela IA com o mesmo nome de um já estimado (sem diferenciar acento ou maiúscula, já com o nome corrigido na revisão) e números por 100 g próximos (kcal ±15%, ou ±10 kcal; cada macro ±5 g) vira o mesmo alimento, e assim entra em "Os de sempre". Valem os números da estimativa mais recente. Os erros do servidor aparecem como uma frase curta, nunca a resposta crua.

**Código de barras:** procura primeiro nos seus alimentos, depois na lista embutida, depois no Open Food Facts (direto do iPhone). Produto achado vira "seu alimento".

**Cópia no servidor:** com um servidor seu, o app manda o `food-log.json` inteiro (refeições, água, meta e seus alimentos; nunca fotos) quando muda, ao abrir ou ao sair do app (views `meals` e `water`). É só de ida: nada é restaurado no iPhone.

## Água

Contada em garrafas de 2 L, nunca em ml. A linha **Água, 2 de 4 L** tem uma gota por garrafa da meta: tocar numa vazia soma uma garrafa, numa cheia tira a última. Segurar a linha soma ou tira além da meta. Grava em `food-log.json` e, no Apple Saúde, uma amostra `dietaryWater` de 2 L por garrafa (`Core/Water.swift`, `iOS/HealthFood.swift`).

Avisos: às **13h** se houver menos de 2 garrafas e às **18h** se a meta (2) não fechou. Não saem se houver outro aviso mais importante a menos de 2 h, nem depois de 6 avisos no dia (`Core/Nudges.swift`); os do compromisso vêm primeiro, depois água, almoço (15h) e proteína (19h30). Registrar as garrafas antes da hora cancela o aviso. A partir das 13h o recado do Kilo também pode cobrar.

## Meta do dia

`NutritionGoal.suggested` (`Core/FoodLog.swift`): Mifflin-St Jeor × 1,4; proteína 2 g/kg; gordura 0,8 g/kg; o resto em carboidrato. Peso, altura, idade, sexo e objetivo ficam em `@AppStorage`; o peso vem do Apple Saúde.

A meta segue a sugestão enquanto você não digitar calorias ou macros: ao abrir a tela e mudar peso, objetivo etc., os números acompanham (grave com "Salvar"). Se você digitar, eles ficam como estão até tocar "Usar a sugestão". O peso do Saúde só substitui o do campo quando há uma pesagem mais nova que a última usada.

## Lista de alimentos

`scripts/foods.py` gera `Shared/Foods/foods.json`:
- 545 alimentos: a TACO e um feijão da TBCA;
- porções caseiras de Pinheiro (2004).

**Seus alimentos de marca** (do export do MyFitnessPal) são pessoais e ficam fora do repositório: `scripts/foods.py --personal` gera um `my-foods.json` que você sobe no seu servidor ([como](../../server/README.md#your-own-foods)). O app baixa esse arquivo na sincronização, no máximo uma vez por dia, e junta em "seus alimentos" sem duplicar (pelo id; o que já está no iPhone não é trocado). A estimativa da Claude também os recebe no catálogo. Sem servidor, nada muda.

Busca: sem acento, por começo de palavra, ordenada por quantas vezes você registrou. "Os de sempre" usa meia-vida de 30 dias.
