# Ambient facts — проверенный локальный набор F1

Статус: содержание F1.01, проверено 2026-11-13. Набор лежит в паке
`characters/rebecca/facts.json`; Core не содержит имени персонажа и не
загружает факты из сети. Источник каждой записи — страница организации,
указанная в `sourceURL`; дата `checked` — дата сверки формулировки с этой
страницей. Это не новости, не медицинские советы и не цитаты: текст —
короткое собственное изложение.

Правила набора:

- 32 факта, у каждого стабильный `id`, тема, источник и дата проверки.
- Формулировки не утверждают ничего о пользователе и не дают прав на действия.
- Числа и превосходные степени даны так, как в источнике; где источник
  допускает диапазон, диапазон сохранён.
- Набор не пополняется автоматически. Новый факт добавляется только вместе
  с проверенным источником и обновлением этой таблицы.
- LLM-перефразирование в F1 не включено; вступление/характерная подача
  хранится в `characters/rebecca/phrases.json` (событие `fact`).

| ID | Тема | Факт | Источник |
|---|---|---|---|
| space-venus-day | space | День на Венере длится 243 земных суток — дольше венерианского года (225 суток). | [NASA Venus Facts](https://science.nasa.gov/venus/facts/) |
| space-mars-sol | space | Марсианские сутки — 24,6 часа, год — около 687 земных суток. | [NASA Mars Facts](https://science.nasa.gov/mars/facts/) |
| space-jupiter-day | space | Юпитер вращается вокруг оси за 9,9 часа — самый короткий день среди планет. | [NASA Jupiter Facts](https://science.nasa.gov/jupiter/facts/) |
| space-saturn-density | space | Средняя плотность Сатурна меньше плотности воды. | [NASA Saturn Facts](https://science.nasa.gov/saturn/facts/) |
| space-mercury-year | space | Меркурий обходит Солнце за 88 земных суток. | [NASA Mercury Facts](https://science.nasa.gov/mercury/facts/) |
| space-neptune-math | space | Нептун нашли в 1846 году после математического предсказания по орбите Урана. | [NASA Neptune Facts](https://science.nasa.gov/neptune/facts/) |
| space-moon-drift | space | Луна удаляется от Земли примерно на 3,8 см в год. | [NASA JPL](https://www.jpl.nasa.gov/news/apollo-11-experiment-continues-to-return-valuable-data/) |
| space-voyager-farthest | space | Voyager 1 — самый далёкий созданный человеком объект; в 2012 году вышел в межзвёздное пространство. | [NASA Voyager 1](https://science.nasa.gov/mission/voyager/voyager-1/) |
| space-iss-orbit | space | МКС облетает Землю примерно за 90 минут; 16 восходов и закатов в сутки. | [NASA ISS Facts](https://www.nasa.gov/international-space-station/space-station-facts-and-figures/) |
| earth-challenger-deep | earth | Challenger Deep — около 10 935 м, глубочайшая известная точка океана. | [NOAA Ocean Exploration](https://oceanexplorer.noaa.gov/ocean-fact/ocean-depth/) |
| earth-pacific-size | earth | Тихий океан по площади больше всей суши вместе взятой. | [NOAA Ocean Exploration](https://oceanexplorer.noaa.gov/ocean-fact/pacific-size/) |
| earth-antarctica-desert | earth | Антарктида — полярная пустыня, хотя почти вся покрыта льдом. | [Britannica — Antarctica](https://kids.britannica.com/scholars/article/Antarctica/109381) |
| earth-baikal-water | earth | Байкал содержит около 20% мировых запасов незамёрзшей пресной воды. | [UNESCO — Lake Baikal](https://whc.unesco.org/en/list/754/) |
| earth-angel-falls | earth | Высота Анхель — 979 м, самый высокий известный водопад. | [Britannica — Angel Falls](https://kids.britannica.com/scholars/article/Angel-Falls/7543) |
| life-octopus-hearts | life | У осьминога три сердца: два для жабр, одно для остального тела. | [NOAA](https://www.noaa.gov/stories/love-is-in-air-and-sea-5-facts-about-affections-of-marine-creatures) |
| life-octopus-blue-blood | life | Голубая кровь осьминога обязана гемоцианину с медью. | [Natural History Museum](https://www.nhm.ac.uk/discover/octopuses-keep-surprising-us-here-are-eight-examples-how.html) |
| life-bamboo-grass | life | Бамбук — древовидный злак, а не дерево; растёт очень быстро. | [Kew](https://www.kew.org/read-and-watch/bamboo-kew-pandas) |
| life-blue-whale-size | life | Синий кит — крупнейшее известное животное в истории Земли; длиннее баскетбольной площадки. | [NOAA Fisheries](https://www.fisheries.noaa.gov/feature-story/big-hearted-blue-whale) |
| life-bee-waggle | life | Пчёлы передают направление и расстояние до еды танцем; фон Фриш получил Нобелевскую премию. | [Nobel Prize 1973](https://www.nobelprize.org/prizes/medicine/1973/press-release/) |
| life-bristlecone-age | life | Сосна остистая из Большого Бассейна живёт более 4 800 лет. | [NPS](https://www.nps.gov/grba/planyourvisit/identifying-bristlecone-pines.htm) |
| life-general-sherman | life | Генерал Шерман — крупнейшее по объёму ствола живое дерево; ствол около 1 400 тонн. | [NPS](https://www.nps.gov/seki/learn/nature/sherman.htm) |
| tech-ada-lovelace | technology | Ада Лавлейс опубликовала пошаговый алгоритм для Аналитической машины в 1843 году. | [Computer History Museum](https://www.computerhistory.org/babbage/adalovelace/) |
| tech-first-website | technology | Первый веб-сайт и сервер заработали в CERN к Рождеству 1990 года. | [CERN](https://home.cern/science/computing/the-birth-of-the-web/short-history-web/) |
| tech-robot-word | technology | «Робот» придуман Карелом Чапеком для R.U.R. и происходит от чешского «robota». | [Britannica — R.U.R.](https://kids.britannica.com/scholars/article/RUR/486334) |
| tech-eiffel-temporary | technology | Эйфелева башня строилась как временная на 20 лет; её сохранили радио и эксперименты. | [The Eiffel Tower](https://www.toureiffel.paris/en/the-monument/key-figures) |
| tech-eiffel-sun | technology | Верх Эйфелевой башни за день описывает дугу диаметром около 15 см из-за нагрева. | [The Eiffel Tower](https://www.toureiffel.paris/en/news/history-and-culture/why-does-eiffel-tower-change-size) |
| tech-statue-liberty | history | Статуя Свободы — подарок Франции, открыта 28 октября 1886 года. | [NPS](https://www.nps.gov/stli/learn/statue-of-liberty-facts.htm) |
| tech-first-photograph | technology | Самый ранний сохранившийся снимок камерой-обскурой сделал Ньепс в 1827 году. | [Harry Ransom Center](https://www.hrc.utexas.edu/niepce-heliograph/) |
| tech-first-balloon | technology | Первый свободный полёт людей на воздушном шаре — 21 ноября 1783 года. | [Smithsonian NASM](https://airandspace.si.edu/stories/editorial/launching-balloon-era) |
| history-shortest-war | history | Англо-занзибарская война 1896 года длилась около 38–40 минут. | [Britannica](https://kids.britannica.com/scholars/article/Anglo-Zanzibar-War/624791) |
| history-great-fire | history | Великий пожар Лондона начался 2 сентября 1666 года в пекарне на Пудинг-лейн. | [London Museum](https://www.londonmuseum.org.uk/collections/london-stories/great-fire-of-london/) |
| history-first-olympics | history | Первые Игры современности прошли в Афинах в 1896 году: 241 спортсмен из 14 стран. | [Olympics — Athens 1896](https://www.olympics.com/en/olympic-games/athens-1896) |

## Проверка и ограничения

- Страницы источников открывались 2026-11-13; проверялась формулировка, а не
  копирование текста. Для Britannica использованы scholarly/kids-версии,
  потому что они публично доступны и содержат те же даты.
- Спорные или требующие контекста числа не включены (например, «сердце
  синего кита весит 1 000 фунтов» имеет разные оценки; температура ядра
  Земли и «видимость Великой стены» исключены).
- Это не гарантия, что источник не изменится после 2026-11-13. При
  следующем изменении набора нужно обновить дату и снова сверить страницу.
- Проверка полноты и отсутствия длинных заимствований — ручная; тесты
  проверяют схему, уникальность ID, длину текста и наличие источника/даты.
