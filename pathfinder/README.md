# Pathfinder

Open **New Pathfinder Scenario** in Minerva, add your background and goals, and choose **Start analysis**. Continue the conversation in its Minerva chat. Compare paths against your priorities, look at the reasons for each rating, and choose a small first experiment. Edit a priority weight, rating, or answer in the panel and choose **Update**. Each accepted write is one Undo step.

The background and goals are saved in the `.minpath` document and sent to the model in the scenario's chat. Pathfinder uses public career sources. The optional web search box gives the chat a terminal to start Claude Code for web search. Changing the box starts a new chat on the next Start or Update.

After reopening a Minerva project, open its `.minpath` document to return to the Pathfinder panel. Files from 0.1.0 open with an empty picture. Starting analysis writes the new scenario to that file.

Annual wages are national BLS figures for the named occupations. The public API allows 25 queries a day without a key, and a new occupation lookup uses one BLS query. A scenario made with Save As shares its original conversation.
